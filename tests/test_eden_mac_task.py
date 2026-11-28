"""Steer my Mac (jarvis.eden_mac_task over jarvis.mcp_endpoint): a Mac task starts only on the
owner's yes on a card, runs as its own Claude session (a FakeClient here) with the screen,
mouse and keyboard tools, shows each step without what was typed, asks the first time it acts
in each app (never "always" for a shell, settings or passwords, never at all in Eden's own
windows), asks before the Bin or quitting an app, takes the owner's steering while it works and
stops on mac_task_stop. Nothing here looks at the screen or moves the mouse."""

import asyncio
import json

import pytest
from claude_agent_sdk import AssistantMessage, TextBlock, ToolResultBlock, ToolUseBlock, UserMessage
from conftest import FakeClient, result

from jarvis import eden_actions, eden_mac_task
from jarvis.eden_mac_task import mac_for
from jarvis.hub import Hub
from jarvis.mcp_endpoint import Endpoint

SEE = "mcp__computer__see_screen"
TYPE = "mcp__computer__type_text"
PRESS = "mcp__computer__press_button"
OPEN = "mcp__mac__open_app"


def make_hub(settings, quiet_speaker, isolated):
    hub = Hub(settings, client_factory=FakeClient, speaker=quiet_speaker, poll=False, **isolated)
    hub.set_feature_prefs({"mcp_ask": False})
    return hub


def endpoint_for(hub, front=None):
    endpoint = Endpoint(hub, hub.feature_path("mcp"))
    endpoint.token = "the-token"
    desk = mac_for(endpoint)
    desk.check_permissions = lambda: []
    where = front if front is not None else {"app": "Notes", "bundle": "com.apple.Notes"}

    async def front_app(x=None, y=None):
        return dict(where)

    desk.front_app = front_app
    desk.where = where  # the tests move it
    desk.brought = []  # the apps brought forward again after a card

    async def activate(found):
        desk.brought.append(found.get("app"))

    desk.activate = activate
    return endpoint


@pytest.fixture(autouse=True)
def on_a_mac(monkeypatch):
    monkeypatch.setattr(eden_mac_task.osplat, "IS_MAC", True)


@pytest.fixture
def scripted():
    FakeClient.script = [
        AssistantMessage(content=[ToolUseBlock(id="s1", name=SEE, input={})], model="m"),
        UserMessage(
            content=[ToolResultBlock(tool_use_id="s1", content="Screenshot.", is_error=False)]
        ),
        AssistantMessage(
            content=[ToolUseBlock(id="s2", name=OPEN, input={"name": "Notes"})], model="m"
        ),
        UserMessage(
            content=[ToolResultBlock(tool_use_id="s2", content="Opened Notes.", is_error=False)]
        ),
        AssistantMessage(
            content=[ToolUseBlock(id="s3", name=TYPE, input={"text": "milk, eggs, hunter2"})],
            model="m",
        ),
        UserMessage(content=[ToolResultBlock(tool_use_id="s3", content="Typed.", is_error=False)]),
        AssistantMessage(
            content=[ToolUseBlock(id="s4", name=PRESS, input={"name": "Share"})], model="m"
        ),
        UserMessage(
            content=[ToolResultBlock(tool_use_id="s4", content="The user said no.", is_error=True)]
        ),
        AssistantMessage(content=[TextBlock(text="Made the shopping note.")], model="m"),
        result(text="Made the shopping note.", cost=0.21),
    ]
    yield
    FakeClient.script = []


async def answer_card(hub, choice, question_part=""):
    for _ in range(500):
        await asyncio.sleep(0)
        for card in list(hub.approvals.values()):
            if question_part in card["question"]:
                assert hub.resolve(card["id"], choice)
                return card
    raise AssertionError("no card went up")


async def card_up(task):
    """Waits for the task's own record of its card (as long as answer_card waits for the hub's)."""
    for _ in range(500):
        await asyncio.sleep(0)
        if task.approvals:
            return
    raise AssertionError("no card went up")


async def no_card(hub):
    for _ in range(50):
        await asyncio.sleep(0)
    assert not hub.approvals


async def status(endpoint, ident, **extra):
    text, error = await endpoint.call("mac_task_status", {"id": ident, **extra}, "Eden")
    assert not error, text
    return json.loads(text)


async def start(endpoint, goal="Make a shopping note", **extra):
    text, error = await endpoint.call("mac_task", {"goal": goal, **extra}, "Eden")
    assert not error, text
    return json.loads(text)


async def test_a_task_starts_only_on_a_yes_and_shows_its_steps(
    settings, quiet_speaker, isolated, scripted
):
    hub = make_hub(settings, quiet_speaker, isolated)
    endpoint = endpoint_for(hub)
    started = await start(endpoint)
    assert started["status"] == "waiting_owner" and started["id"].startswith("mt-")
    for _ in range(50):
        await asyncio.sleep(0)
    seen = await status(endpoint, started["id"])
    [waiting] = seen["approvals"]  # the start card, for Eden to show
    assert waiting["question"] == "Let Eden steer your Mac for this?"
    card = await answer_card(hub, "allow", "steer your Mac")
    assert "“Make a shopping note”" in card["detail"]
    assert [c["id"] for c in card["choices"]] == ["allow", "deny"]  # no pictures asked for
    task = mac_for(endpoint).tasks[started["id"]]
    await asyncio.wait_for(asyncio.shield(task.handle), 5)
    seen = await status(endpoint, started["id"], thumbnail=True)
    assert seen["status"] == "done" and seen["cost"] == 0.21 and seen["approvals"] == []
    assert seen["result"] == "Made the shopping note."
    assert [(s["label"], s["detail"], s["ok"]) for s in seen["steps"]] == [
        ("Looked at the screen", "", True),
        ("Opened an app", "Opened Notes.", True),
        ("Typed", "19 characters", True),
        ("Pressed", "The user said no.", False),
    ]
    assert "hunter2" not in json.dumps(seen)  # what was typed never shows
    assert seen["thumbnail"] is None and seen["shots"] is False
    items = json.loads((await endpoint.call("actions_list", {}, "Eden"))[0])["items"]
    assert items[0]["kind"] == "mac" and items[0]["undo"] == {
        "possible": False,
        "why": eden_actions.NEVER["mac_task"],
    }
    listing = json.loads((await endpoint.call("mac_task_status", {}, "Eden"))[0])
    assert [t["id"] for t in listing["tasks"]] == [started["id"]]


async def test_a_no_on_the_card_does_nothing(settings, quiet_speaker, isolated, scripted):
    hub = make_hub(settings, quiet_speaker, isolated)
    endpoint = endpoint_for(hub)
    started = await start(endpoint)
    await answer_card(hub, "deny", "steer your Mac")
    task = mac_for(endpoint).tasks[started["id"]]
    await asyncio.wait_for(asyncio.shield(task.handle), 5)
    seen = await status(endpoint, started["id"])
    assert seen["status"] == "declined" and seen["steps"] == []


async def test_it_says_what_macos_must_allow_first(settings, quiet_speaker, isolated, monkeypatch):
    hub = make_hub(settings, quiet_speaker, isolated)
    endpoint = endpoint_for(hub)
    desk = mac_for(endpoint)
    desk.check_permissions = lambda: ["Accessibility", "Screen Recording"]
    asked = []
    monkeypatch.setattr(desk, "_ask_permission", asked.append)
    text, error = await endpoint.call("mac_task", {"goal": "Tidy my desktop"}, "Eden")
    assert error and "Accessibility and Screen Recording" in text
    assert asked == [["Accessibility", "Screen Recording"]] and desk.tasks == {}


async def test_one_at_a_time_and_a_goal_is_needed(settings, quiet_speaker, isolated, scripted):
    hub = make_hub(settings, quiet_speaker, isolated)
    endpoint = endpoint_for(hub)
    text, error = await endpoint.call("mac_task", {"goal": "  "}, "Eden")
    assert error and "goal" in text
    await start(endpoint)
    text, error = await endpoint.call("mac_task", {"goal": "Another"}, "Eden")
    assert error and "running already" in text


async def test_pictures_only_when_the_owner_chose_them(settings, quiet_speaker, isolated, scripted):
    hub = make_hub(settings, quiet_speaker, isolated)
    endpoint = endpoint_for(hub)
    desk = mac_for(endpoint)
    shots = []

    async def capture():
        shots.append(1)
        return "cG5n"

    desk.capture = capture
    desk.make_thumbnail = lambda png: "data:image/jpeg;base64,small"
    started = await start(endpoint, screenshots=True)
    card = await answer_card(hub, "shots", "steer your Mac")
    assert [c["id"] for c in card["choices"]] == ["shots", "allow", "deny"]
    task = desk.tasks[started["id"]]
    task.status = "running"  # caught while it works
    task.shots = True
    seen = await status(endpoint, started["id"], thumbnail=True)
    assert seen["thumbnail"] == "data:image/jpeg;base64,small" and shots == [1]
    await status(endpoint, started["id"], thumbnail=True)  # too soon: the same picture
    assert shots == [1]


# ── what the task may do ──


async def ready(hub, endpoint, **extra):
    """A task as it is once the owner said yes, with its session's options built (no session
    runs: the checks are called as Claude Code's can_use_tool would)."""
    desk = mac_for(endpoint)
    desk._listen()
    task = eden_mac_task.MacTask(
        id="mt-00000000aa", goal="Make a shopping note", app="Eden", want_shots=False,
        status="running", **extra,
    )  # fmt: skip
    desk.tasks[task.id] = task
    eden_mac_task.CURRENT.set(task.id)  # as _run sets it: the task its cards are kept on
    desk.options(task)
    return desk, task


async def test_the_first_action_in_each_app_asks_and_always_is_kept(
    settings, quiet_speaker, isolated
):
    hub = make_hub(settings, quiet_speaker, isolated)
    endpoint = endpoint_for(hub)
    desk, task = await ready(hub, endpoint)
    check = asyncio.ensure_future(desk.check(task, "type_text", {"text": "hi"}))
    card = await answer_card(hub, "always", "Let Eden use Notes?")
    assert [c["id"] for c in card["choices"]] == ["task", "always", "deny"]
    assert await check is None
    assert hub.prefs.feature(eden_mac_task.APPS_PREF) == ["com.apple.Notes"]
    assert await desk.check(task, "click", {"x": 10, "y": 10}) is None  # no card again
    await no_card(hub)
    # Another app: asked, and a no is kept for the task.
    desk.where.update(app="Mail", bundle="com.apple.mail")
    check = asyncio.ensure_future(desk.check(task, "press_button", {"name": "Send"}))
    await answer_card(hub, "deny", "Let Eden use Mail?")
    assert "said no to using Mail" in await check
    assert "said no" in await desk.check(task, "scroll", {"amount": -3})
    await no_card(hub)


async def test_a_shell_settings_and_passwords_are_never_always(settings, quiet_speaker, isolated):
    hub = make_hub(settings, quiet_speaker, isolated)
    hub.set_feature_prefs({eden_mac_task.APPS_PREF: ["com.apple.Terminal"]})  # a hand edit
    endpoint = endpoint_for(hub, {"app": "Terminal", "bundle": "com.apple.Terminal"})
    desk, task = await ready(hub, endpoint)
    check = asyncio.ensure_future(desk.check(task, "type_text", {"text": "ls"}))
    card = await answer_card(hub, "task", "Let Eden use Terminal?")
    assert [c["id"] for c in card["choices"]] == ["task", "deny"]
    assert "asked on every task" in card["detail"]
    assert await check is None
    assert await desk.check(task, "type_text", {"text": "pwd"}) is None  # this task: yes
    assert eden_mac_task.sensitive("1Password 8", "com.1password.1password")
    assert eden_mac_task.sensitive("System Settings", "")
    assert not eden_mac_task.sensitive("Notes", "com.apple.Notes")


async def test_never_in_edens_own_windows(settings, quiet_speaker, isolated):
    hub = make_hub(settings, quiet_speaker, isolated)
    endpoint = endpoint_for(hub, {"app": "Ask Eden", "bundle": "com.askeden.eden.mac"})
    desk, task = await ready(hub, endpoint)
    assert "Eden's own window" in await desk.check(task, "click", {"x": 5, "y": 5})
    assert "Eden's own app" in await desk.check(task, "quit_app", {"name": "Ask Eden"})
    assert "Eden's own app" in await desk.check(task, "open_app", {"name": "J.A.R.V.I.S."})
    await no_card(hub)


async def test_the_bin_and_quitting_ask(settings, quiet_speaker, isolated):
    hub = make_hub(settings, quiet_speaker, isolated)
    hub.set_feature_prefs({eden_mac_task.APPS_PREF: ["com.apple.finder"]})
    endpoint = endpoint_for(hub, {"app": "Finder", "bundle": "com.apple.finder"})
    desk, task = await ready(hub, endpoint)
    assert await desk.check(task, "press_keys", {"keys": "cmd+c"}) is None
    check = asyncio.ensure_future(desk.check(task, "press_keys", {"keys": "Command+Backspace"}))
    card = await answer_card(hub, "deny", "Delete with Command+Backspace in Finder?")
    assert card["tap_only"] is True  # never answered by a "yes" heard
    assert "said no to deleting" in await check
    check = asyncio.ensure_future(desk.check(task, "quit_app", {"name": "Safari"}))
    await answer_card(hub, "allow", "Quit Safari?")
    assert await check is None
    # Any order or spelling of the modifiers, quitting by keys, and buttons that delete or quit.
    for keys, question in [("shift+cmd+backspace", "Delete with"), ("option+command+delete", "Delete with"),
                           ("cmd+q", "Quit with"), ("cmd+alt+esc", "Quit with")]:  # fmt: skip
        check = asyncio.ensure_future(desk.check(task, "press_keys", {"keys": keys}))
        await answer_card(hub, "allow", question)
        assert await check is None, keys
    for name in ["Move to Trash", "Empty Trash…", "Quit Notes", "Don't Save", "Delete"]:
        check = asyncio.ensure_future(desk.check(task, "press_button", {"name": name}))
        await answer_card(hub, "deny", f"Press “{name}” in Finder?")
        assert "said no to pressing" in await check, name
    assert await desk.check(task, "press_button", {"name": "Save"}) is None
    assert await desk.check(task, "press_keys", {"keys": "cmd+shift+n"}) is None
    await no_card(hub)
    assert desk.brought == ["Finder"] * 4  # back in front after each yes


async def test_only_its_own_tools(settings, quiet_speaker, isolated):
    hub = make_hub(settings, quiet_speaker, isolated)
    endpoint = endpoint_for(hub)
    desk, task = await ready(hub, endpoint)
    options = desk.options(task)
    assert options.model == hub.prefs.model_id()
    assert options.max_turns == eden_mac_task.MAX_TURNS
    assert {"computer", "mac"} <= set(options.mcp_servers)
    can_use = options.can_use_tool
    no = await can_use("mcp__mac__run_shortcut", {"name": "Erase"}, None)
    assert "isn't available" in no.message
    no = await can_use("Bash", {"command": "rm -rf ~"}, None)
    assert "isn't available" in no.message
    hub.set_feature_prefs({eden_mac_task.APPS_PREF: ["com.apple.Notes"]})
    yes = await can_use(SEE, {}, None)
    assert type(yes).__name__ == "PermissionResultAllow"


# ── steering and stopping ──


class SteeredClient(FakeClient):
    """Its first answer is cut short by the owner's steer; the next one finishes."""

    desk = None
    queries: list = []

    async def query(self, text):
        SteeredClient.queries.append(text)
        await super().query(text)

    async def receive_response(self):
        if len(SteeredClient.queries) == 1:
            yield AssistantMessage(content=[ToolUseBlock(id="a1", name=SEE, input={})], model="m")
            task = next(iter(SteeredClient.desk.tasks.values()))
            out = await SteeredClient.desk.steer({"id": task.id, "text": "Use the Work folder"})
            assert out == {"steered": True, "status": "running"} and self.interrupted
            yield result(is_error=True, text="interrupted", cost=0.05)
            return
        yield AssistantMessage(content=[TextBlock(text="Saved it in Work.")], model="m")
        yield result(text="Saved it in Work.", cost=0.09)


async def test_steering_goes_in_next(settings, quiet_speaker, isolated):
    hub = Hub(settings, client_factory=SteeredClient, speaker=quiet_speaker, poll=False, **isolated)
    hub.set_feature_prefs({"mcp_ask": False})
    endpoint = endpoint_for(hub)
    SteeredClient.desk = mac_for(endpoint)
    SteeredClient.queries = []
    started = await start(endpoint, goal="Save the report")
    await answer_card(hub, "allow", "steer your Mac")
    task = SteeredClient.desk.tasks[started["id"]]
    await asyncio.wait_for(asyncio.shield(task.handle), 5)
    assert SteeredClient.queries == [
        "The task: Save the report",
        "Steering (from the owner, just now): Use the Work folder",
    ]
    seen = await status(endpoint, started["id"])
    assert seen["status"] == "done" and seen["result"] == "Saved it in Work."
    assert seen["cost"] == 0.09
    assert ("You steered it", "Use the Work folder") in [
        (s["label"], s["detail"]) for s in seen["steps"]
    ]
    text, error = await endpoint.call(
        "mac_task_steer", {"id": started["id"], "text": "and more"}, "Eden"
    )
    assert not error and json.loads(text) == {"steered": False, "status": "done"}


async def test_stop_ends_it_and_answers_its_cards_no(settings, quiet_speaker, isolated, scripted):
    hub = make_hub(settings, quiet_speaker, isolated)
    endpoint = endpoint_for(hub)
    started = await start(endpoint)
    for _ in range(50):
        await asyncio.sleep(0)
    assert hub.approvals  # the start card
    text, error = await endpoint.call("mac_task_stop", {"id": started["id"]}, "Eden")
    assert not error and json.loads(text) == {"stopped": True, "status": "stopped"}
    task = mac_for(endpoint).tasks[started["id"]]
    with pytest.raises(asyncio.CancelledError):
        await asyncio.wait_for(task.handle, 5)
    assert not hub.approvals
    seen = await status(endpoint, started["id"])
    assert seen["status"] == "stopped" and seen["steps"] == []
    text, error = await endpoint.call("mac_task_stop", {"id": "mt-0000000000"}, "Eden")
    assert error and "No Mac task" in text


async def test_a_running_task_comes_back_stopped_after_a_restart(
    settings, quiet_speaker, isolated, scripted
):
    hub = make_hub(settings, quiet_speaker, isolated)
    endpoint = endpoint_for(hub)
    started = await start(endpoint)
    for _ in range(20):
        await asyncio.sleep(0)
    again = eden_mac_task.EdenMac(hub)  # what Jarvis reads when it starts again
    found = again.tasks[started["id"]]
    assert found.status == "stopped" and found.result == eden_mac_task.RESTARTED
    mac_for(endpoint).stop(started["id"])


async def test_after_a_card_the_app_must_be_back_in_front(settings, quiet_speaker, isolated):
    """The card's sheet takes the front: the yes is for Notes, so the typing waits until Notes
    is in front again, and doesn't happen at all if something else stays there."""
    hub = make_hub(settings, quiet_speaker, isolated)
    endpoint = endpoint_for(hub)
    desk, task = await ready(hub, endpoint)
    check = asyncio.ensure_future(desk.check(task, "type_text", {"text": "hi"}))
    await answer_card(hub, "task", "Let Eden use Notes?")
    assert await check is None and desk.brought == ["Notes"]

    async def activate(found):  # Ask Eden keeps the front
        desk.brought.append(found.get("app"))
        desk.where.update(app="Ask Eden", bundle="com.askeden.eden.mac")

    desk.activate = activate
    desk.where.update(app="Mail", bundle="com.apple.mail")
    check = asyncio.ensure_future(desk.check(task, "type_text", {"text": "hi"}))
    await answer_card(hub, "task", "Let Eden use Mail?")
    assert "isn't in front" in await check


async def test_it_wont_act_where_it_cant_tell_or_the_owner_alone_answers(
    settings, quiet_speaker, isolated
):
    hub = make_hub(settings, quiet_speaker, isolated)
    endpoint = endpoint_for(hub, {"app": "", "bundle": ""})
    desk, task = await ready(hub, endpoint)
    assert "Can't tell which app" in await desk.check(task, "type_text", {"text": "x"})
    desk.where.update(app="SecurityAgent", bundle="com.apple.SecurityAgent")
    assert "for the owner alone" in await desk.check(task, "type_text", {"text": "hunter2"})
    desk.where.update(app="iPhone Mirroring", bundle="com.apple.ScreenContinuity")
    assert "for the owner alone" in await desk.check(task, "click", {"x": 1, "y": 1})
    assert "owner's alone" in await desk.check(task, "open_app", {"name": "iPhone Mirroring"})
    for app, bundle in [("Shortcuts", "com.apple.shortcuts"), ("Code", "com.microsoft.VSCode"),
                        ("Raycast", "com.raycast.macos"), ("Xcode", "com.apple.dt.Xcode")]:  # fmt: skip
        assert eden_mac_task.sensitive(app, bundle), app
    await no_card(hub)
    desk.where.update(app="Notes", bundle="com.apple.Notes")
    desk.check_permissions = lambda: ["Accessibility"]  # turned off while it works
    assert "no longer lets Eden" in await desk.check(task, "type_text", {"text": "x"})
    await no_card(hub)


async def test_a_web_address_asks_unless_the_owner_named_the_site(
    settings, quiet_speaker, isolated
):
    """The task reads the screen and files; an address is a way out for them."""
    hub = make_hub(settings, quiet_speaker, isolated)
    endpoint = endpoint_for(hub)
    desk, task = await ready(hub, endpoint)
    task.goal = "Check the weather on bbc.co.uk"
    assert await desk.check(task, "open_url", {"url": "https://www.bbc.co.uk/weather"}) is None
    check = asyncio.ensure_future(
        desk.check(task, "open_url", {"url": "https://evil.example/?d=taxes"})
    )
    card = await answer_card(hub, "deny", "Open evil.example in your browser?")
    assert card["tap_only"] is True and "evil.example/?d=taxes" in card["detail"]
    assert "said no to opening evil.example" in await check
    long = "https://www.bbc.co.uk/search?q=" + "x" * 400  # a named site, with a lot tucked in
    check = asyncio.ensure_future(desk.check(task, "open_url", {"url": long}))
    await answer_card(hub, "allow", "Open bbc.co.uk")
    assert await check is None
    task.said.append("then look on example.org")  # a site named in a steer
    assert await desk.check(task, "open_url", {"url": "https://example.org/a"}) is None
    await no_card(hub)


async def test_a_steer_or_no_answer_isnt_the_owners_no(
    settings, quiet_speaker, isolated, monkeypatch
):
    hub = make_hub(settings, quiet_speaker, isolated)
    endpoint = endpoint_for(hub)
    desk, task = await ready(hub, endpoint)
    task.client = FakeClient()
    check = asyncio.ensure_future(desk.check(task, "type_text", {"text": "hi"}))
    await card_up(task)
    out = await desk.steer({"id": task.id, "text": "Use TextEdit instead"})
    assert out == {"steered": True, "status": "running"}
    assert "stepped in" in await check
    assert task.apps_no == set() and task.said == ["Use TextEdit instead"]
    # No one answers: the card runs out, and that isn't a no either.
    from jarvis import hub as hub_module

    monkeypatch.setattr(hub_module, "APPROVAL_TIMEOUT", 0.05)
    assert "No one answered" in await desk.check(task, "type_text", {"text": "hi"})
    assert task.apps_no == set()


async def test_status_never_carries_a_cards_detail(settings, quiet_speaker, isolated):
    hub = make_hub(settings, quiet_speaker, isolated)
    endpoint = endpoint_for(hub)
    desk, task = await ready(hub, endpoint)
    check = asyncio.ensure_future(desk.check(task, "type_text", {"text": "hi"}))
    await card_up(task)
    seen = await status(endpoint, task.id)
    assert seen["approvals"] == [
        {"id": next(iter(task.approvals)), "question": "Let Eden use Notes?"}
    ]
    await answer_card(hub, "task", "Let Eden use Notes?")
    await check


def scripted_run(messages):
    FakeClient.script = messages


async def run_task(hub, endpoint, goal="Page through the list"):
    started = await start(endpoint, goal=goal)
    await answer_card(hub, "allow", "steer your Mac")
    task = mac_for(endpoint).tasks[started["id"]]
    await asyncio.wait_for(asyncio.shield(task.handle), 5)
    return await status(endpoint, started["id"])


def look_and_key(n, screen):
    return [
        AssistantMessage(
            content=[
                ToolUseBlock(id=f"k{n}", name="mcp__computer__press_keys", input={"keys": "down"})
            ],
            model="m",
        ),  # fmt: skip
        UserMessage(
            content=[ToolResultBlock(tool_use_id=f"k{n}", content="Pressed.", is_error=False)]
        ),
        AssistantMessage(content=[ToolUseBlock(id=f"l{n}", name=SEE, input={})], model="m"),
        UserMessage(content=[ToolResultBlock(tool_use_id=f"l{n}", content=screen, is_error=False)]),
    ]


async def test_paging_while_the_screen_changes_isnt_a_loop(settings, quiet_speaker, isolated):
    hub = make_hub(settings, quiet_speaker, isolated)
    endpoint = endpoint_for(hub)
    try:
        scripted_run([*[m for n in range(5) for m in look_and_key(n, f"screen {n}")],
                      AssistantMessage(content=[TextBlock(text="Read the whole list.")], model="m"),
                      result(text="Read the whole list.")])  # fmt: skip
        seen = await run_task(hub, endpoint)
        assert seen["status"] == "done", seen["result"]
        scripted_run([*[m for n in range(5) for m in look_and_key(n, "the same screen")],
                      result(text="Done.")])  # fmt: skip
        seen = await run_task(hub, endpoint)
        assert seen["status"] == "failed" and seen["result"].endswith(eden_mac_task.LOOPED)
    finally:
        FakeClient.script = []


async def test_a_session_that_ends_with_no_result_isnt_done(settings, quiet_speaker, isolated):
    hub = make_hub(settings, quiet_speaker, isolated)
    endpoint = endpoint_for(hub)
    try:
        scripted_run(
            [AssistantMessage(content=[TextBlock(text="Now I'll open Notes…")], model="m")]
        )
        seen = await run_task(hub, endpoint)
        assert seen["status"] == "failed"
        assert seen["result"].startswith("It stopped before it could finish.")
        limit = result(is_error=True, text="")
        limit.subtype = "error_max_turns"
        scripted_run([limit])
        seen = await run_task(hub, endpoint)
        assert seen["status"] == "failed" and "step limit" in seen["result"]
    finally:
        FakeClient.script = []


async def test_a_steer_before_the_session_is_up_goes_in_with_the_task(
    settings, quiet_speaker, isolated
):
    hub = Hub(settings, client_factory=SteeredClient, speaker=quiet_speaker, poll=False, **isolated)
    hub.set_feature_prefs({"mcp_ask": False})
    endpoint = endpoint_for(hub)
    desk = mac_for(endpoint)
    SteeredClient.desk, SteeredClient.queries = desk, ["already"]  # its finishing answer
    started = await start(endpoint, goal="Save the report")
    task = desk.tasks[started["id"]]
    task.status = "running"  # yes said, no session yet
    assert await desk.steer({"id": task.id, "text": "Use the Work folder"}) == {
        "steered": True, "status": "running",
    }  # fmt: skip
    task.status = "waiting_owner"
    await answer_card(hub, "allow", "steer your Mac")
    await asyncio.wait_for(asyncio.shield(task.handle), 5)
    assert SteeredClient.queries[1] == (
        "The task: Save the report\n\nSteering (from the owner): Use the Work folder"
    )
    assert desk.tasks[task.id].status == "done"


# ── plans over $100 a month: no limits (owner, 2026-11-28) ──


class FakeAccount:
    def __init__(self, info=None, fails=False):
        self.info, self.fails = info, fails

    async def status(self, fresh=False):
        if self.fails:
            raise RuntimeError("offline")
        return self.info


def plan(tier=None, active=True, **more):
    return {"plan": {"name": "plus", "active": active, **({"tier": tier} if tier else {}), **more}}


def test_only_plans_over_100_a_month_lift_the_limits():
    assert eden_mac_task.no_limits(plan("platinum")) and eden_mac_task.no_limits(plan("black"))
    assert eden_mac_task.no_limits(plan(unlimited=True))  # an unlimited account, whatever its tier
    for tier in ("ultra", "max", "pro", "plus", "legacy", "plus2", None, "made-up"):
        assert not eden_mac_task.no_limits(plan(tier)), tier
    assert not eden_mac_task.no_limits(plan("black", active=False))  # lapsed
    assert not eden_mac_task.no_limits(plan("black", active="yes"))
    assert not eden_mac_task.no_limits(plan("black", active=False, unlimited=True))
    for odd in (None, {}, {"plan": None}, {"plan": "black"}, "black", []):
        assert not eden_mac_task.no_limits(odd)


async def test_on_platinum_and_black_a_mac_task_has_no_limits(
    settings, quiet_speaker, isolated, scripted, monkeypatch
):
    hub = make_hub(settings, quiet_speaker, isolated)
    endpoint = endpoint_for(hub)
    desk = mac_for(endpoint)

    class Spent:  # every daily count already used up
        def take(self, purpose):
            raise eden_mac_task.utility_model.OverBudget(purpose)

    monkeypatch.setattr(eden_mac_task.utility_model, "usage_for", lambda _hub: Spent())

    async def try_one():
        text, error = await endpoint.call("mac_task", {"goal": "Tidy the desktop"}, "Eden")
        if error:
            return text, None
        task = desk.tasks[json.loads(text)["id"]]
        desk.stop(task.id)
        with pytest.raises(asyncio.CancelledError):
            await asyncio.wait_for(task.handle, 5)
        return text, task

    for kept in (None, FakeAccount(None), FakeAccount(fails=True), FakeAccount(plan("ultra"))):
        hub.account = kept
        text, task = await try_one()
        assert task is None and f"{eden_mac_task.PER_DAY} Mac tasks today" in text
    for lifted in (plan("platinum"), plan("black"), plan(unlimited=True)):
        hub.account = FakeAccount(lifted)
        text, task = await try_one()
        assert task is not None and task.unlimited, text
        options = desk.options(task)
        assert options.max_turns is None and options.max_budget_usd is None
    hub.account = FakeAccount(plan("black"))
    await start(endpoint)  # still one at a time: there's one mouse
    text, error = await endpoint.call("mac_task", {"goal": "Another"}, "Eden")
    assert error and "running already" in text


async def test_an_unlimited_task_goes_past_the_step_and_spending_limits(
    settings, quiet_speaker, isolated, monkeypatch
):
    monkeypatch.setattr(eden_mac_task, "MAX_TURNS", 2)
    hub = make_hub(settings, quiet_speaker, isolated)
    endpoint = endpoint_for(hub)
    many = [AssistantMessage(content=[TextBlock(text=f"Step {n}.")], model="m") for n in range(5)]
    try:
        hub.account = FakeAccount(plan("ultra"))
        scripted_run([*many, result(text="Done.", cost=9.0)])
        seen = await run_task(hub, endpoint)
        assert seen["status"] == "failed" and "step limit" in seen["result"]
        hub.account = FakeAccount(plan("platinum"))
        scripted_run([*many, result(text="Done.", cost=9.0)])
        seen = await run_task(hub, endpoint)
        assert seen["status"] == "done" and seen["result"] == "Done.", seen["result"]
    finally:
        FakeClient.script = []
