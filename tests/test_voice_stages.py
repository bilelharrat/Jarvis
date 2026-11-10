"""Where a spoken request's time goes (hub.Stages): the first-sound line counts from the
owner's last word, with the quiet waited out, the time in line, the transcription, the voice
check and the answer each shown. Before, it counted from when the utterance left the
queue, so a request held up behind a busy room still read "0.10s after you stopped
talking". Canned audio and a fake transcriber: no microphone."""

import asyncio
import logging
import re
import time

from test_hub import Listener, make_hub
from test_voice_id import Words, speech

from jarvis import hub as hub_module


async def test_a_spoken_request_carries_its_stages(settings, quiet_speaker, isolated):
    hub = make_hub(settings, quiet_speaker, isolated=isolated)
    hub.listener_factory = Listener
    await hub.start()
    hub.set_prefs({"hands_free": True})
    hub.transcriber = Words("Jarvis, what's on tomorrow?", 0.2)
    asked = []

    async def fake_ask(request, **kw):
        asked.append((request, kw.get("stages")))
        return ""

    hub.ask = fake_ask
    # The utterance ended half a second ago: something ahead of it held it in line.
    ended = time.monotonic() - 0.5
    hub._heard.put_nowait(("full", ended, speech("owner")))
    deadline = time.monotonic() + 30  # a busy Mac can take seconds over it
    while not asked and time.monotonic() < deadline:
        await asyncio.sleep(0.01)
    asked_by = time.monotonic()
    ((request, stages),) = asked
    assert request == "what's on tomorrow"
    assert stages.endpoint == hub_module.HANDS_FREE_ENDPOINT
    # In line from when it ended (not from when it left the line), then the transcriber's
    # 0.2 s; together never more than the time it has really been since it ended.
    assert stages.queued >= 0.45 and stages.stt >= 0.2
    assert stages.queued + stages.stt <= asked_by - ended
    hub._heard.put_nowait(None)


async def test_the_first_sound_line_counts_from_the_last_word(
    settings, quiet_speaker, isolated, caplog
):
    hub = make_hub(settings, quiet_speaker, isolated=isolated)
    now = time.monotonic()
    hub._asked_at = now - 0.7
    hub._turn_stages = hub_module.Stages(spoke_end=now - 2.5, endpoint=1.1, queued=0.4, stt=0.3)
    hub._voice_wait = 0.05
    hub._first_sound_logged = False
    with caplog.at_level(logging.INFO, logger="jarvis"):
        hub._on_speaking(True)
    (line,) = [r.getMessage() for r in caplog.records if r.getMessage().startswith("first sound")]
    numbers = [float(n) for n in re.findall(r"(\d+\.\d+)s", line)]
    total, endpoint, queued, stt, check, answering, request = numbers
    assert 2.5 <= total < 2.6 and (endpoint, queued, stt, check) == (1.1, 0.4, 0.3, 0.05)
    assert 0.7 <= answering < 0.8 and request == answering
    assert "after you stopped talking (end of speech" in line


async def test_a_typed_request_has_no_spoken_stages(settings, quiet_speaker, isolated, caplog):
    hub = make_hub(settings, quiet_speaker, isolated=isolated)
    hub._asked_at = time.monotonic() - 0.4
    hub._turn_stages = None
    hub._first_sound_logged = False
    with caplog.at_level(logging.INFO, logger="jarvis"):
        hub._on_speaking(True)
    (line,) = [r.getMessage() for r in caplog.records if r.getMessage().startswith("first sound")]
    assert re.fullmatch(r"first sound 0\.4\ds after the request", line)


async def test_the_first_sound_line_shows_when_claudes_first_words_came(
    settings, quiet_speaker, isolated, caplog
):
    hub = make_hub(settings, quiet_speaker, isolated=isolated)
    now = time.monotonic()
    hub._asked_at = now - 0.7
    hub._turn_stages = hub_module.Stages(spoke_end=now - 2.5, endpoint=0.2, queued=0.0, stt=0.1)
    hub._voice_wait = 0.0
    hub._first_sound_logged = False
    hub.turn = {"rid": "r1", "user": "hi", "reply": ""}
    delta = {"type": "content_block_delta", "delta": {"type": "text_delta", "text": "  "}}
    hub._on_stream("r1", delta)
    assert hub._first_text_at == 0.0  # (blank words aren't words)
    hub._on_stream("r1", {**delta, "delta": {"type": "text_delta", "text": "Two"}})
    first = hub._first_text_at
    assert now <= first <= time.monotonic()
    hub._on_stream("r1", {**delta, "delta": {"type": "text_delta", "text": " meetings."}})
    assert hub._first_text_at == first  # the first words only
    hub._first_text_at = now - 0.3  # (as if they came 0.4 s into the answer)
    with caplog.at_level(logging.INFO, logger="jarvis"):
        hub._on_speaking(True)
    (line,) = [r.getMessage() for r in caplog.records if r.getMessage().startswith("first sound")]
    assert re.search(r"answering 0\.7\ds; Claude's first words 0\.40s\), 0\.7\ds after", line)


async def test_a_turn_that_ended_silently_gives_a_later_sound_no_first_sound_line(
    settings, quiet_speaker, isolated, caplog
):
    hub = make_hub(settings, quiet_speaker, isolated=isolated)
    await hub.start()
    await hub.ask("what's on tomorrow?")
    with caplog.at_level(logging.INFO, logger="jarvis"):
        hub._on_speaking(True)  # a heads-up an hour later, say
    assert not [r for r in caplog.records if r.getMessage().startswith("first sound")]


class Counting(Words):
    def __init__(self, text: str):
        super().__init__(text)
        self.calls = 0

    def transcribe(self, audio, hints=None):
        self.calls += 1
        return super().transcribe(audio, hints)


async def _until(check, seconds=10.0):
    deadline = time.monotonic() + seconds
    while not check() and time.monotonic() < deadline:
        await asyncio.sleep(0.01)
    assert check()


async def test_the_whole_utterance_uses_the_early_transcript_when_nothing_followed(
    settings, quiet_speaker, isolated
):
    hub = make_hub(settings, quiet_speaker, isolated=isolated)
    hub.listener_factory = Listener
    await hub.start()
    hub.set_prefs({"hands_free": True})
    words = hub.transcriber = Counting("we should get lunch on Friday")  # not for Jarvis
    heard = []

    async def on_heard(text):
        heard.append(text)

    hub.on_heard = on_heard
    audio = speech("owner")
    hub._heard.put_nowait(("early", 41, audio, time.monotonic()))
    await _until(lambda: hub._early_heard is not None)
    hub._heard.put_nowait(("full", time.monotonic(), audio, 41))
    await _until(lambda: len(heard) == 1)
    assert heard == ["we should get lunch on Friday"] and words.calls == 1  # heard once
    # Talking after the copy (the listener names no copy): heard again, whole.
    hub._heard.put_nowait(("early", 42, audio, time.monotonic()))
    await _until(lambda: words.calls == 2)
    hub._heard.put_nowait(("full", time.monotonic(), audio, 0))
    await _until(lambda: len(heard) == 2)
    assert words.calls == 3
    # Another utterance's copy is never taken for this one.
    hub._heard.put_nowait(("early", 43, audio, time.monotonic()))
    await _until(lambda: words.calls == 4)
    hub._heard.put_nowait(("full", time.monotonic(), audio, 44))
    await _until(lambda: len(heard) == 3)
    assert words.calls == 5
    hub._heard.put_nowait(None)
