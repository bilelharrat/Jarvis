"""Whisper on the Mac's GPU (listen.Transcriber with whisper.cpp): used once loaded, with
faster-whisper's settings; the CPU hears until then, and whenever it fails. Fakes only: no
model, no download, no Metal."""

import logging
import sys
import threading
import types

import numpy as np
import pytest

from jarvis import listen
from jarvis.listen import Transcriber

AUDIO = np.zeros(16000, dtype=np.float32)


class Segment:
    def __init__(self, text):
        self.text = text


class FakeGpu:
    """whisper.cpp's Model: hears `plain`, or `hinted` when the prompt has the name."""

    def __init__(self, plain, hinted=None, fail=False):
        self.plain, self.hinted, self.fail, self.calls = plain, hinted, fail, []

    def transcribe(self, media, **params):
        if self.fail:
            raise RuntimeError("Metal went away")
        self.calls.append(params)
        hinted = self.hinted is not None and "Jarvis" in params.get("initial_prompt", "")
        return [Segment(self.hinted if hinted else self.plain)]


class FakeCpu:
    def __init__(self, text):
        self.text, self.calls = text, 0

    def transcribe(self, _audio, **_options):
        self.calls += 1
        return [Segment(self.text)], None


def ear(gpu=None, cpu_text="from the CPU"):
    stt = Transcriber("base.en")
    cpu = FakeCpu(cpu_text)
    stt._load = lambda: cpu
    stt._gpu, stt._gpu_off = gpu, gpu is None
    return stt, cpu


@pytest.mark.parametrize(
    ("platform_", "machine", "model", "language", "env", "wanted"),
    [
        ("darwin", "arm64", "base.en", "en", "", True),
        ("darwin", "arm64", "small.en", "en", "gpu", True),
        ("darwin", "arm64", "base.en", "en", "cpu", False),  # the owner's way back
        ("darwin", "arm64", "base.en", "en", " CPU ", False),
        ("darwin", "arm64", "small", "zh", "", False),  # Mandarin: as before
        ("darwin", "arm64", "base.en", "zh", "", False),
        ("darwin", "arm64", "large-v3", "en", "", False),  # not one it has
        ("darwin", "x86_64", "base.en", "en", "", False),  # an Intel Mac
        ("win32", "AMD64", "base.en", "en", "", False),
    ],
)
def test_the_gpu_is_for_english_models_on_apple_silicon(
    monkeypatch, platform_, machine, model, language, env, wanted
):
    monkeypatch.setattr(listen.sys, "platform", platform_)
    monkeypatch.setattr(listen.platform, "machine", lambda: machine)
    monkeypatch.setenv("JARVIS_STT_ENGINE", env)
    assert listen.gpu_wanted(model, language) is wanted


def test_tests_hear_on_the_cpu_by_default():
    assert Transcriber("base.en")._gpu_off is True  # (conftest: nothing downloads)


def test_once_loaded_the_gpu_hears_with_faster_whispers_settings():
    gpu = FakeGpu(" Open my mail. ")
    stt, cpu = ear(gpu)
    assert stt.transcribe(AUDIO) == "Open my mail." and stt.engine() == "gpu"
    assert cpu.calls == 0
    (params,) = gpu.calls
    assert params == {
        "language": "en",
        "initial_prompt": "",
        "no_context": True,
        "single_segment": True,
        "suppress_non_speech_tokens": True,
    }
    # Learned words are its prompt, as they are faster-whisper's hotwords; never the name.
    stt.transcribe(AUDIO, "Jarvis Okin Hormuz")
    assert gpu.calls[-1]["initial_prompt"] == "Okin Hormuz"


@pytest.mark.parametrize("said", ["[BLANK_AUDIO]", " [Music] ", "[BLANK_AUDIO] [BLANK_AUDIO]"])
def test_what_it_writes_for_no_words_is_no_words(said):
    stt, _cpu = ear(FakeGpu(said))
    assert stt.transcribe(AUDIO) == ""


def test_a_tag_inside_speech_is_dropped_and_the_words_kept():
    stt, _cpu = ear(FakeGpu("[Music] Jarvis, what's on tomorrow?"))
    assert stt.transcribe(AUDIO) == "Jarvis, what's on tomorrow?"


def test_a_near_miss_is_heard_again_with_the_name_on_the_gpu_too():
    gpu = FakeGpu("Okay, job is how many emails?", "Okay Jarvis, how many emails?")
    stt, _cpu = ear(gpu)
    assert stt.transcribe(AUDIO) == "Okay Jarvis, how many emails?"
    assert [c["initial_prompt"] for c in gpu.calls] == ["", "Jarvis"]


def test_a_gpu_failure_never_loses_the_utterance_and_the_cpu_hears_from_then_on(caplog):
    gpu = FakeGpu("unused", fail=True)
    stt, cpu = ear(gpu)
    assert stt.transcribe(AUDIO) == "from the CPU"
    assert stt._gpu is None and stt._gpu_off and stt.engine() == "cpu"
    assert "speech back on the CPU" in caplog.text
    loads = []
    stt._load_gpu = lambda: loads.append(1)
    assert stt.transcribe(AUDIO) == "from the CPU" and cpu.calls == 2 and loads == []


def test_until_it_is_loaded_the_cpu_hears_and_the_gpu_loads_beside_it():
    stt, cpu = ear()
    stt._gpu_off = False  # wanted, not there yet
    started = threading.Event()
    stt._load_gpu = started.set
    assert stt.transcribe(AUDIO) == "from the CPU" and cpu.calls == 1
    assert started.wait(5)


def _pywhispercpp(monkeypatch, model_class):
    package = types.ModuleType("pywhispercpp")
    module = types.ModuleType("pywhispercpp.model")
    module.Model = model_class
    monkeypatch.setitem(sys.modules, "pywhispercpp", package)
    monkeypatch.setitem(sys.modules, "pywhispercpp.model", module)


def test_loading_the_gpu_engine(monkeypatch, caplog):
    made = []

    class Model:
        def __init__(self, name, **kw):
            made.append((name, kw))

    _pywhispercpp(monkeypatch, Model)
    caplog.set_level(logging.INFO, logger=listen.log.name)
    stt, _cpu = ear()
    stt._gpu_off = False
    stt._load_gpu()
    assert stt.engine() == "gpu" and made[0][0] == "base.en"
    assert made[0][1]["redirect_whispercpp_logs_to"] is None  # its log stays out of ours
    assert "speech on the GPU: base.en" in caplog.text
    stt._load_gpu()  # loaded: not again
    assert len(made) == 1


def test_a_gpu_engine_that_cannot_load_leaves_the_cpu_hearing(monkeypatch, caplog):
    class Model:
        def __init__(self, *_a, **_kw):
            raise OSError("no network for the model")

    _pywhispercpp(monkeypatch, Model)
    stt, _cpu = ear()
    stt._gpu_off = False
    stt._load_gpu()
    assert stt._gpu is None and stt._gpu_off and not stt._gpu_loading
    assert "speech stays on the CPU" in caplog.text
    assert stt.transcribe(AUDIO) == "from the CPU"
