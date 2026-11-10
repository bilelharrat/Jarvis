"""Calls the owner asks for later: scheduled with a yes now, placed by the Mac at the time."""

import json
from datetime import datetime, timedelta
from types import SimpleNamespace

import pytest

from jarvis import answering
from jarvis.features import scheduled_calls as sc
from jarvis.phone import MESSAGE_LIMIT, PhoneError

NOW = datetime(2026, 11, 9, 14, 0, 0)  # a Monday, 2 PM
NUMBER = "+14155550188"


class FakePhone:
    def __init__(self):
        self.refuse = ""
        self.placed = []
        self.fail = ""

    def prefs(self):
        return SimpleNamespace(phone_from="+16504182384")

    def opening(self):
        return "Hello, this is Jarvis, Bilel's AI assistant, with a message for you"

    def check_someone(self, number, message):
        if self.refuse:
            raise PhoneError(self.refuse)

    async def call_someone(self, number, message):
        if self.fail:
            raise PhoneError(self.fail)
        self.placed.append((number, message))
        return "CA" + "1" * 32


class FakeDesk:
    def __init__(self):
        self.errands = []
        self.refuse = ""

    async def _number(self, to):
        if to == "Sam":
            return "Sam Lee", NUMBER
        if to == "":
            raise PhoneError("Say who to call: a phone number, or a name in Contacts.")
        return "", to

    async def prepare_errand(self, to, goal, details=None, *, name="", limits=None):
        if self.refuse:
            raise PhoneError(self.refuse)
        who, number = await self._number(to)
        return answering.ErrandPlan(
            goal, dict(details or {}), answering.call_limits(limits), who or number, number, "Bilel"
        )

    async def errand(self, to, goal, details=None, **kw):
        if self.refuse:
            raise PhoneError(self.refuse)
        self.errands.append((to, goal, dict(details or {}), kw))
        return "Calling now."


class Rig:
    def __init__(self, tmp_path, answers=()):
        self.now = NOW.timestamp()
        self.answers = list(answers)
        self.cards = []
        self.alerts = []
        self.followed = []
        self.phone = FakePhone()
        self.desk = FakeDesk()
        self.hub = SimpleNamespace(
            answering=self.desk,
            phone=self.phone,
            language="en",
            feature_path=lambda name: tmp_path / name,
            call_gate=self.gate,
            notify=self.alerts.append,
            _follow_call=lambda sid, who: self.followed.append((sid, who)),
        )
        self.calls = sc.ScheduledCalls(self.hub, clock=lambda: self.now)

    async def gate(self, question, detail, spoken=""):
        self.cards.append((question, detail, spoken))
        return self.answers.pop(0) if self.answers else False

    def later(self, **delta):
        self.now += timedelta(**delta).total_seconds()


def say(**kw):
    return {"to": "Sam", "in_minutes": 30, "message": "I'm running late.", **kw}


# ── the time ──


def test_a_time_is_said_as_today_tomorrow_or_the_date():
    def at(**kw):
        return sc.when_said(NOW + timedelta(**kw), NOW)

    assert at(minutes=45) == "today at 2:45 PM"
    assert at(hours=1) == "today at 3 PM"
    assert at(days=1) == "tomorrow at 2 PM"
    assert at(days=3) == "Thursday, November 12th, at 2 PM"
    assert sc.late_said(30) == "1 minute" and sc.late_said(7 * 60) == "7 minutes"
    assert sc.late_said(3 * 3600) == "3 hours"


@pytest.mark.parametrize(
    ("args", "why"),
    [
        ({}, "When?"),
        ({"in_minutes": 5, "at": "2026-11-09T15:00"}, "not both"),
        ({"in_minutes": "soon"}, "number of minutes"),
        ({"at": "tomorrow-ish"}, "local time like"),
        ({"in_minutes": 0}, "too soon"),
        ({"at": "2026-11-09T13:00"}, "too soon or has passed"),
        ({"in_minutes": 8 * 24 * 60}, "at most 7 days"),
    ],
)
async def test_a_time_that_cannot_be_kept_is_refused_before_anyone_is_asked(tmp_path, args, why):
    r = Rig(tmp_path, answers=[True])
    with pytest.raises(PhoneError, match=why):
        await r.calls.make({"to": "Sam", "message": "Hi", **args})
    assert r.cards == [] and r.calls.schedule.items == []


async def test_a_clock_time_and_minutes_both_work(tmp_path):
    r = Rig(tmp_path, answers=[True, True])
    await r.calls.make({"to": "Sam", "message": "Hi", "at": "2026-11-09T15:30"})
    await r.calls.make({"to": "Sam", "message": "Hello", "in_minutes": 90})
    first, second = r.calls.schedule.items
    assert datetime.fromtimestamp(first.due) == datetime(2026, 11, 9, 15, 30)
    assert datetime.fromtimestamp(second.due) == datetime(2026, 11, 9, 15, 30)


# ── asking, once, for exactly what will be said ──


async def test_a_message_call_is_scheduled_after_one_yes_that_shows_who_when_and_what(tmp_path):
    r = Rig(tmp_path, answers=[True])
    said = await r.calls.make(say())
    [(question, detail, spoken)] = r.cards
    assert question == "Call Sam Lee today at 2:30 PM from your Twilio number?"
    assert f"To Sam Lee ({NUMBER}), from +16504182384, today at 2:30 PM:" in detail
    assert "I'm running late." in detail and "cancel it until then" in detail
    assert spoken.startswith("Here's what I'll tell Sam Lee, today at 2:30 PM.")
    assert said.startswith("Scheduled: the call to Sam Lee today at 2:30 PM")
    [item] = r.calls.schedule.items
    assert (item.kind, item.number, item.message) == ("message", NUMBER, "I'm running late.")
    assert datetime.fromtimestamp(item.due) == NOW + timedelta(minutes=30)
    assert r.phone.placed == []  # nothing is called now
    # It outlives a restart.
    again = sc.Schedule(tmp_path / sc.FILE)
    assert [i.id for i in again.items] == [item.id]


async def test_no_from_the_owner_schedules_nothing(tmp_path):
    r = Rig(tmp_path, answers=[False])
    with pytest.raises(PhoneError, match="said no. Nothing was scheduled"):
        await r.calls.make(say())
    assert r.calls.schedule.items == [] and not (tmp_path / sc.FILE).exists()


async def test_what_cannot_be_called_is_refused_before_the_owner_is_asked(tmp_path):
    r = Rig(tmp_path, answers=[True])
    r.phone.refuse = "That's the Twilio number I call from."
    with pytest.raises(PhoneError, match="Twilio number"):
        await r.calls.make(say())
    r.phone.refuse = ""
    with pytest.raises(PhoneError, match="Say who to call"):
        await r.calls.make(say(to=""))
    with pytest.raises(PhoneError, match="one of them"):
        await r.calls.make(say(message="", goal=""))
    with pytest.raises(PhoneError, match="one of them"):
        await r.calls.make(say(goal="Ask about my order."))
    assert r.cards == [] and r.calls.schedule.items == []


async def test_a_conversation_call_shows_the_errand_card_with_its_limits_and_the_time(tmp_path):
    r = Rig(tmp_path, answers=[True])
    await r.calls.make(
        {
            "to": "Sam",
            "in_minutes": 60,
            "goal": "Ask if the order is ready.",
            "details": "Order 4471",
            "may_commit": True,
            "max_amount": 40,
            "currency": "$",
        }
    )
    [(question, detail, spoken)] = r.cards
    assert question == "Call Sam Lee today at 3 PM for you?"
    assert (
        f"To Sam Lee ({answering.shown_number(NUMBER)}), from your Twilio number, today at 3 PM."
        in detail
    )
    assert "Ask if the order is ready." in detail and "Order 4471" in detail
    assert "up to $40 in total" in detail and "cancel it until then" in detail
    assert spoken == "Ask if the order is ready. Shall I call Sam Lee today at 3 PM?"
    [item] = r.calls.schedule.items
    assert (
        item.kind == "errand" and item.limits["commit"] is True and item.limits["max_amount"] == 40
    )
    assert item.details == {"What you may tell them": "Order 4471"}
    r.desk.refuse = "Jarvis needs a Claude API key."
    with pytest.raises(PhoneError, match="Claude API key"):
        await r.calls.make({"to": "Sam", "in_minutes": 90, "goal": "Ask."})
    assert len(r.cards) == 1


async def test_the_list_has_a_limit_and_the_same_call_is_not_scheduled_twice(tmp_path):
    r = Rig(tmp_path, answers=[True] * 20)
    await r.calls.make(say())
    with pytest.raises(PhoneError, match="already scheduled"):
        await r.calls.make(say())
    for n in range(sc.MAX_PENDING - 1):
        await r.calls.make(say(message=f"Message {n}", in_minutes=40 + n))
    assert len(r.calls.schedule.items) == sc.MAX_PENDING
    with pytest.raises(PhoneError, match="already 10 calls waiting"):
        await r.calls.make(say(message="One more", in_minutes=300))
    long = "x" * (MESSAGE_LIMIT + 50)
    r.calls.schedule.items.clear()
    r.phone.refuse = f"That's {len(long)} characters."
    with pytest.raises(PhoneError, match="characters"):
        await r.calls.make(say(message=long))


# ── placing them ──


async def test_nothing_is_placed_before_its_time_and_the_call_goes_once_at_it(tmp_path):
    r = Rig(tmp_path, answers=[True])
    await r.calls.make(say())
    assert await r.calls.fire_due() == 0 and r.phone.placed == []
    r.later(minutes=29, seconds=59)
    assert await r.calls.fire_due() == 0
    r.later(seconds=1)
    assert await r.calls.fire_due() == 1
    assert r.phone.placed == [(NUMBER, "I'm running late.")]
    assert r.followed == [("CA" + "1" * 32, "Sam Lee")]  # how it went comes back as a heads-up
    [alert] = r.alerts
    assert alert.text == "Calling Sam Lee now, as you scheduled." and alert.kind == "call"
    assert r.cards == r.cards[:1]  # (the one yes, from when it was scheduled)
    assert await r.calls.fire_due() == 0 and len(r.phone.placed) == 1  # never twice
    assert sc.Schedule(tmp_path / sc.FILE).items == []


async def test_a_conversation_call_is_placed_without_asking_again_within_its_card(tmp_path):
    r = Rig(tmp_path, answers=[True])
    await r.calls.make(
        {"to": "Sam", "in_minutes": 5, "goal": "Ask if it's ready.", "may_commit": True}
    )
    r.later(minutes=5)
    assert await r.calls.fire_due() == 1
    [(to, goal, details, kw)] = r.desk.errands
    assert (to, goal) == (NUMBER, "Ask if it's ready.")
    assert kw["approved"] is True and kw["name"] == "Sam Lee" and kw["limits"]["commit"] is True
    assert len(r.cards) == 1


async def test_a_call_far_past_its_time_is_not_made_and_the_owner_is_told(tmp_path):
    r = Rig(tmp_path, answers=[True])
    await r.calls.make(say())
    r.later(minutes=30, seconds=sc.GRACE + 1)  # the Mac was off, and comes back
    assert await r.calls.fire_due() == 0
    assert r.phone.placed == []
    [alert] = r.alerts
    assert alert.text == (
        "The call to Sam Lee that you scheduled for today at 2:30 PM wasn't made: it was "
        "10 minutes late, because the Mac wasn't running at the time."
    )
    assert sc.Schedule(tmp_path / sc.FILE).items == []
    # Just inside the grace period it still goes.
    r2 = Rig(tmp_path / "again", answers=[True])
    await r2.calls.make(say())
    r2.later(minutes=30, seconds=sc.GRACE)
    assert await r2.calls.fire_due() == 1


async def test_a_call_that_cannot_go_at_its_time_says_why_and_is_dropped(tmp_path):
    r = Rig(tmp_path, answers=[True, True])
    await r.calls.make(say())
    await r.calls.make({"to": "Sam", "in_minutes": 31, "goal": "Ask."})
    r.phone.refuse = "You've called people 5 times in the last hour."
    r.desk.refuse = "Jarvis needs a Claude API key."
    r.later(minutes=31)
    assert await r.calls.fire_due() == 0
    assert [a.text for a in r.alerts] == [
        "The call to Sam Lee that you scheduled for today at 2:30 PM wasn't made: "
        "You've called people 5 times in the last hour.",
        "The call to Sam Lee that you scheduled for today at 2:31 PM wasn't made: "
        "Jarvis needs a Claude API key.",
    ]
    assert r.phone.placed == [] and r.calls.schedule.items == []


async def test_a_failure_in_one_call_does_not_stop_the_next_or_repeat(tmp_path, caplog):
    r = Rig(tmp_path, answers=[True, True])
    await r.calls.make(say())
    await r.calls.make(say(message="Second", in_minutes=31))

    async def boom(number, message):
        if message == "I'm running late.":
            raise RuntimeError("network")
        r.phone.placed.append((number, message))
        return ""

    r.phone.call_someone = boom
    r.later(minutes=31)
    assert await r.calls.fire_due() == 1
    assert r.phone.placed == [(NUMBER, "Second")]
    assert r.alerts[0].text.endswith("wasn't made: something went wrong")
    assert r.alerts[-1].text == "Calling Sam Lee now, as you scheduled."
    assert await r.calls.fire_due() == 0


async def test_the_chinese_owner_hears_the_card_and_the_heads_up_in_chinese(tmp_path):
    r = Rig(tmp_path, answers=[True])
    r.hub.language = "zh"
    await r.calls.make(say())
    question, detail, spoken = r.cards[0]
    assert question == "要在today at 2:30 PM用你的 Twilio 号码打给Sam Lee吗？"
    assert "到时间这通电话会由这台 Mac 自己拨出" in detail
    r.later(minutes=30)
    await r.calls.fire_due()
    assert r.alerts[0].text == "正在按你的安排打给Sam Lee。"
    assert r.alerts[0].title == "已安排的电话"


# ── looking at them and cancelling ──


async def test_they_can_be_listed_and_cancelled_by_id_or_name(tmp_path):
    r = Rig(tmp_path, answers=[True, True, True])
    assert r.calls.listing() == "No calls are scheduled."
    await r.calls.make(say())
    await r.calls.make({"to": NUMBER, "in_minutes": 50, "message": "Hi there"})
    await r.calls.make({"to": "+16505550110", "in_minutes": 55, "message": "Hello again"})
    first, second, third = r.calls.schedule.items
    listed = r.calls.listing()
    assert (
        f"{first.id}: message to Sam Lee ((415) 555-0188) today at 2:30 PM: I'm running late."
        in listed
    )
    assert r.calls.cancel("nobody").startswith("No scheduled call matches")
    assert r.calls.cancel("0188").startswith("More than one matches")  # Sam's number, twice
    assert r.calls.cancel(first.id) == "Cancelled the scheduled call to Sam Lee."
    assert r.calls.cancel("550110") == "Cancelled the scheduled call to (650) 555-0110."
    assert [i.id for i in r.calls.schedule.items] == [second.id]
    assert r.calls.cancel("").startswith("No scheduled call matches")
    r.later(minutes=60)
    assert await r.calls.fire_due() == 1 and r.phone.placed == [(NUMBER, "Hi there")]
    assert sc.Schedule(tmp_path / sc.FILE).items == []


# ── the file ──


def test_a_damaged_file_is_set_aside_and_bad_entries_are_dropped(tmp_path):
    path = tmp_path / sc.FILE
    path.write_text("{not json")
    assert sc.Schedule(path).items == []
    assert (tmp_path / (sc.FILE + ".bad")).read_text() == "{not json"
    good = {"id": "a1", "kind": "message", "number": NUMBER, "due": 5, "message": "Hi"}
    path.write_text(
        json.dumps(
            [
                good,
                {**good, "id": "a2", "kind": "carrier-pigeon"},
                {**good, "id": "a3", "message": ""},
                {**good, "id": "a4", "due": "soon"},
                {**good, "id": "a5", "kind": "errand", "message": "", "goal": "Ask.", "details": 7},
                "nonsense",
            ]
        )
    )
    assert [i.id for i in sc.Schedule(path).items] == ["a1", "a5"]
    path.write_text('{"a": 1}')
    assert sc.Schedule(path).items == []


# ── wiring ──


def test_it_registers_its_loop_and_tools_only_when_calls_can_be_placed(tmp_path):
    seen = {"loops": [], "servers": []}
    base = {
        "feature_path": lambda name: tmp_path / name,
        "register_loop": lambda name, factory: seen["loops"].append(name),
        "register_server": lambda name, build, **kw: seen["servers"].append((name, build(), kw)),
    }
    sc.install(SimpleNamespace(answering=None, **base))
    assert seen == {"loops": [], "servers": []}
    hub = SimpleNamespace(answering=FakeDesk(), phone=FakePhone(), language="en", **base)
    sc.install(hub)
    assert seen["loops"] == ["scheduled_calls"]
    [(name, server, kw)] = seen["servers"]
    assert name == "scheduled_calls" and server["name"] == "scheduled_calls"
    assert "never tell them you can't schedule calls" in kw["prompt"]
    assert set(kw["labels"]) == {"schedule_call", "cancel_scheduled_call"}
    assert kw["quiet"] == ["list_scheduled_calls"]
    assert not (tmp_path / sc.FILE).exists()  # installing touches no file
    from jarvis.hub import PERSONAL_LOOPS

    assert "scheduled_calls" in PERSONAL_LOOPS
