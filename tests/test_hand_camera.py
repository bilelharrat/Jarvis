"""The camera hand control watches is a setting kept by the camera's name (features/hand_camera.py)."""

from jarvis import prefs
from jarvis.features import hand_camera


def test_the_setting_is_registered_with_the_macs_default():
    default, clean = prefs.FEATURE_PREFS[hand_camera.KEY]
    assert default == ""
    assert clean("Brio 100") == "Brio 100"


def test_a_name_is_kept_on_one_line_and_never_long():
    _default, clean = prefs.FEATURE_PREFS[hand_camera.KEY]
    assert clean("  Brio\n 100\t") == "Brio 100"
    assert clean("") == ""  # back to the Mac's default
    assert len(clean("x" * 500)) == hand_camera.MAX_NAME
    for junk in (None, 5, ["Brio 100"], {"name": "Brio 100"}, True):
        assert clean(junk) is None, junk  # the old pick stays


def test_the_window_can_change_it_and_it_is_read_back():
    p = prefs.Prefs()
    assert p.feature(hand_camera.KEY) == ""  # nothing picked: the Mac's default
    cleaned = prefs.clean_feature_values({hand_camera.KEY: " Brio  100 "})
    assert cleaned == {hand_camera.KEY: "Brio 100"}
    p.features = cleaned
    assert p.feature(hand_camera.KEY) == "Brio 100"
    assert prefs.clean_feature_values({hand_camera.KEY: 42}) == {}  # junk: the old one stays
