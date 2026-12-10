import datetime, json, os, shutil, subprocess, sys, tempfile, time, unittest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SCRIPTS = os.path.join(ROOT, "scripts")
EXAMPLE_CONFIG = os.path.join(ROOT, "examples", "config")
FIXTURE = os.path.join(ROOT, "tests", "fixtures", "facts.json")
sys.path.insert(0, SCRIPTS)


def run(script, *args, check=True):
    p = subprocess.run([sys.executable, os.path.join(SCRIPTS, script), *args], capture_output=True, text=True)
    if check and p.returncode != 0:
        raise AssertionError(f"{script} failed: {p.stderr or p.stdout}")
    return p


class RenderTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.mkdtemp()
        self.state = os.path.join(self.tmp, "state")
        os.makedirs(self.state)
        shutil.copy(FIXTURE, os.path.join(self.state, "facts.json"))
        self.out = os.path.join(self.tmp, "out.html")

    def tearDown(self):
        shutil.rmtree(self.tmp)

    def render(self, config=EXAMPLE_CONFIG):
        run("render.py", "example", "--config-dir", config, "--state-dir", self.state, "--out", self.out)
        with open(self.out) as f:
            return f.read()

    def test_tabs_and_pr_links(self):
        html = self.render()
        for tab in ("#overview", "#happened", "#next"):
            self.assertIn(f'href="{tab}"', html)
        self.assertIn('href="https://github.com/acme/widgets/pull/12"', html)

    def test_ci_chip_links_to_the_build(self):
        html = self.render()
        self.assertIn('href="https://ci.example/builds/2"', html)
        self.assertIn("CI fail", html)
        self.assertIn("no CI", html)

    def test_merged_pr_links_to_its_checks(self):
        self.assertIn("/pull/11/checks", self.render())

    def test_unmatched_pr_is_unsorted_not_dropped(self):
        html = self.render()
        self.assertIn("Unsorted", html)
        self.assertIn("Unrelated tweak", html)

    def test_exclude_pattern_hides_a_repo(self):
        self.assertNotIn("Excluded by pattern", self.render())

    def test_ignored_section_is_collapsed(self):
        html = self.render()
        self.assertIn("Collapsed: Old, to look at later", html)

    def test_needs_item_drops_when_its_pr_is_no_longer_open(self):
        cfg = os.path.join(self.tmp, "cfg")
        shutil.copytree(EXAMPLE_CONFIG, cfg)
        path = os.path.join(self.state, "facts.json")
        with open(path) as f: facts = json.load(f)
        facts["prs"] = [p for p in facts["prs"] if p["n"] != 12]
        with open(path, "w") as f: json.dump(facts, f)
        html = self.render(cfg)
        self.assertNotIn("Review the open widgets PR.", html)
        self.assertIn("Nothing is waiting on you", html)

    def test_preview_is_titled_and_styled_differently_from_live(self):
        live = self.render()
        run("render.py", "example", "--config-dir", EXAMPLE_CONFIG, "--state-dir", self.state, "--out", self.out, "--preview")
        with open(self.out) as f: preview = f.read()
        self.assertIn("<title>PREVIEW: In-Flight Review (scratch)</title>", preview)
        self.assertIn('class="preview"', preview)
        self.assertIn("preview-bar", preview)
        self.assertIn("<title>In-Flight Review</title>", live)
        self.assertNotIn('class="preview"', live)

    def test_needs_item_shows_while_its_pr_is_open(self):
        self.assertIn("Review the open widgets PR.", self.render())

    def test_rows_marked_you_appear_under_needs(self):
        cfg = os.path.join(self.tmp, "cfg")
        shutil.copytree(EXAMPLE_CONFIG, cfg)
        page = os.path.join(cfg, "pages", "example.json")
        with open(page) as f: data = json.load(f)
        data["threads"][0]["next"] = [{"text": "Decide on the cutover", "you": True}]
        with open(page, "w") as f: json.dump(data, f)
        self.assertIn("Decide on the cutover", self.render(cfg))


class PageFeaturesTest(unittest.TestCase):
    """Features a hand-built page needs: scope, row-claimed tasks, fragments, extra tabs, popups, a merged ledger."""

    def setUp(self):
        self.tmp = tempfile.mkdtemp()
        self.state = os.path.join(self.tmp, "state")
        os.makedirs(self.state)
        shutil.copy(FIXTURE, os.path.join(self.state, "facts.json"))
        self.cfg = os.path.join(self.tmp, "cfg")
        os.makedirs(os.path.join(self.cfg, "pages", "p"))
        self.page = {"id": "p", "title": "P", "lede": "Lede with <code>markup</code>.", "threads": [
            {"id": "cache", "title": "Cache", "status": "now", "goal": "Faster widgets.",
             "next": [{"text": "Tune <code>ttl</code>", "task": "aaaa1111", "kind": "perf", "tone": "warn"},
                      {"text": "Sign off on the cache", "you": True}],
             "then": [{"text": "Back up v1", "task": "bbbb2222"}],
             "parked": [{"text": "Someday: rewrite it"}]}]}

    def tearDown(self):
        shutil.rmtree(self.tmp)

    def render(self, *extra):
        with open(os.path.join(self.cfg, "pages", "p.json"), "w") as f: json.dump(self.page, f)
        out = os.path.join(self.tmp, "out.html")
        p = run("render.py", "p", "--config-dir", self.cfg, "--state-dir", self.state, "--out", out, *extra)
        with open(out) as f: return f.read(), p.stdout

    def write(self, name, text):
        with open(os.path.join(self.cfg, "pages", "p", name), "w") as f: f.write(text)

    def popup_tasks(self, html):
        blob = html.split('<script id="inflight-data" type="application/json">')[1].split("</script>")[0]
        return {t["uuid"][:8]: t for t in json.loads(blob)["tasks"]}

    def test_include_rule_needs_every_key_and_paths_match_files(self):
        self.page["include"] = {"prs": [{"repos": ["widgets"]}, {"repos": ["infra"], "pr_paths": "^services/db/"}], "tasks": [{"task_projects": ["widgets"]}]}
        html, _ = self.render()
        self.assertIn("Migrate database to v2", html)
        self.assertNotIn("Unrelated tweak", html)
        self.assertNotIn("Water the plants", html)
        self.page["include"]["prs"][1]["pr_paths"] = "^charts/"
        self.assertNotIn("Migrate database to v2", self.render()[0])

    def test_a_row_claims_its_task_even_outside_the_scope(self):
        self.page["include"] = {"tasks": [{"task_projects": ["widgets"]}]}
        html, out = self.render()
        self.assertIn("Back up v1", html)
        self.assertIn("unsorted tasks: 0", out)

    def test_config_prose_is_html_and_fact_text_is_escaped(self):
        html, _ = self.render()
        self.assertIn("Lede with <code>markup</code>.", html)
        self.assertIn("Tune <code>ttl</code>", html)

    def test_now_sections_feed_up_next_and_you_rows_feed_needs(self):
        html, _ = self.render()
        overview = html.split('id="v-overview"')[1].split('id="v-happened"')[0]
        up = overview.split("Up next")[1].split("Sections")[0]
        self.assertIn("Tune <code>ttl</code>", up)
        self.assertIn("Sign off on the cache", overview.split("Needs you")[1].split("Up next")[0])
        self.assertNotIn("Sign off on the cache", up)

    def test_a_task_tagged_with_a_needs_tag_is_listed_under_needs_once(self):
        with open(os.path.join(self.state, "facts.json")) as f: facts = json.load(f)
        for k in facts["tasks"]:
            if k["id8"] in ("dddd4444", "cccc3333", "bbbb2222"): k["tags"] = ["me"]
        with open(os.path.join(self.state, "facts.json"), "w") as f: json.dump(facts, f)
        self.page["needs_tags"] = ["me"]
        self.page["threads"][0]["then"] = [{"text": "Back up v1", "task": "bbbb2222", "you": True}]
        html, _ = self.render()
        needs = html.split('id="v-overview"')[1].split("Needs you")[1].split("Up next")[0]
        self.assertIn("Water the plants", needs)
        self.assertEqual(needs.count('data-t="bbbb2222"'), 1)
        self.assertNotIn("Write the cache ADR", needs)

    def test_then_and_parked_rows_show_on_whats_next(self):
        nxt = self.render()[0].split('id="v-next"')[1]
        self.assertIn("<h4>Then</h4>", nxt)
        self.assertIn("Parked (1)", nxt)
        self.assertIn("Someday: rewrite it", nxt)

    def test_fragments_add_overview_blocks_tabs_and_css(self):
        self.write("today.html", "<h2>Service status</h2>")
        self.write("caps.html", '<ul><li class="task" data-t="dddd4444"><div>Water</div></li></ul>')
        self.write("page.css", ".capgrid{gap:3px}")
        self.page.update(overview_html=["today.html"], tabs=[{"id": "caps", "title": "Capabilities", "file": "caps.html"}], css="page.css")
        html, _ = self.render()
        self.assertIn('href="#caps"', html)
        self.assertIn('<div id="v-caps" hidden>', html)
        self.assertIn("<h2>Service status</h2>", html.split('id="v-overview"')[1].split('id="v-happened"')[0])
        self.assertIn(".capgrid{gap:3px}", html)
        self.assertIn("dddd4444", self.popup_tasks(html))

    def test_a_task_shown_in_a_fragment_is_not_unsorted(self):
        self.page["include"] = {"tasks": [{"task_projects": ["garden"]}]}
        self.assertIn("unsorted tasks: 1", self.render()[1])
        self.write("caps.html", '<li class="task" data-t="dddd4444">Water</li>')
        self.page["tabs"] = [{"id": "caps", "title": "Caps", "file": "caps.html"}]
        self.assertIn("unsorted tasks: 0", self.render()[1])
        with open(os.path.join(self.state, "p.unsorted.json")) as f: self.assertEqual(json.load(f)["tasks"], [])

    def test_popups_carry_annotations_and_finished_refs_are_reported(self):
        self.page["threads"][0]["next"].append({"text": "Old ADR", "task": "cccc3333"})
        html, out = self.render()
        tasks = self.popup_tasks(html)
        self.assertEqual(tasks["aaaa1111"]["annotations"], ["2026-01-10: hit rate is 40%"])
        self.assertNotIn("cccc3333", tasks)
        self.assertNotIn("Old ADR", html)
        self.write("caps.html", '<li class="task" data-t="cccc3333">x</li>')
        self.page["tabs"] = [{"id": "caps", "title": "Caps", "file": "caps.html"}]
        self.assertIn("no longer pending, drop these rows: cccc3333", self.render()[1])

    def test_a_session_linked_to_a_finished_task_is_not_a_row_to_drop(self):
        self.session(id="local_1", title="Done work", state="running", page="p", tasks=["cccc3333"])
        html, out = self.render()
        self.assertIn("task cccc3333", html)
        self.assertNotIn("no longer pending", out)
        self.assertNotIn("cccc3333", self.popup_tasks(html))

    def test_a_hidden_row_for_a_finished_task_is_reported(self):
        self.page["threads"][0]["next"].append({"text": "Old ADR", "task": "cccc3333"})
        self.assertIn("no longer pending, drop these rows: cccc3333", self.render()[1])

    def test_history_filters_group_by_repo_and_auto_events_can_be_off(self):
        self.page.update(filters=[{"id": "w", "label": "widgets", "repos": ["widgets"]}], auto_events=False,
                         history=[{"date": "2026-01-14", "group": "w", "text": "Shipped <a href=\"#x\">the cache</a>"}])
        happened = self.render()[0].split('id="v-happened"')[1].split('id="v-next"')[0]
        self.assertIn('data-f="w">widgets</button>', happened)
        self.assertIn('<div class="row ev" data-g="w">', happened)
        self.assertNotIn("merged · checks", happened)

    def test_shipped_by_repo_reads_the_ledger_beyond_the_window(self):
        with open(os.path.join(self.state, "ledger.json"), "w") as f:
            json.dump([{"repo": "acme/widgets", "short": "widgets", "n": 2, "title": "Ancient fix", "url": "https://github.com/acme/widgets/pull/2", "date": "2025-06-01"}], f)
        happened = self.render()[0].split('id="v-happened"')[1].split('id="v-next"')[0]
        shipped = happened.split("Shipped, by repo")[1]
        self.assertIn("Ancient fix", shipped)
        self.assertIn("Fix widget leak", shipped)
        self.assertNotIn("Ancient fix", happened.split("Shipped, by repo")[0])

    def session(self, **row):
        row.setdefault("updated", "2999-01-01T00:00")
        os.makedirs(os.path.join(self.state, "sessions"), exist_ok=True)
        with open(os.path.join(self.state, "sessions", row["id"] + ".json"), "w") as f: json.dump(row, f)

    def overview_sessions(self):
        html, _ = self.render()
        part = html.split('id="v-overview"')[1].split('id="v-happened"')[0]
        return part.split("Active sessions")[1].split("<h2>Sections")[0] if "Active sessions" in part else ""

    def test_session_tasks_badge_rows_and_reach_the_popup(self):
        self.session(id="local_1", title="Tuning", state="running", page="p", tasks=["aaaa1111"])
        html, _ = self.render()
        self.assertIn("in session", html)
        blob = json.loads(html.split('<script id="inflight-data" type="application/json">')[1].split("</script>")[0])
        self.assertEqual(blob["sessions"][0]["tasks"], ["aaaa1111"])

    def test_an_unassigned_session_shows_where_the_scope_takes_its_repo(self):
        self.page["include"] = {"prs": [{"repos": ["widgets"]}, {"repos": ["infra"], "pr_paths": "^services/"}]}
        self.session(id="local_w", state="running", repo="widgets", branch="cache-ttl")
        self.session(id="local_i", state="running", repo="infra", branch="db")
        self.session(id="local_g", state="running", repo="garden", branch="main")
        shown = self.overview_sessions()
        self.assertIn("widgets · cache-ttl", shown)
        self.assertNotIn("infra · db", shown, "a path-scoped repo needs a person to place the session")
        self.assertNotIn("garden", shown)

    def test_assigning_a_page_or_claiming_a_task_places_a_session(self):
        self.page["include"] = {"prs": [{"repos": ["widgets"]}]}
        self.session(id="local_i", state="running", repo="infra", branch="db", page="p")
        self.session(id="local_t", state="running", repo="garden", branch="x", tasks=["bbbb2222"])
        self.session(id="local_o", state="running", repo="widgets", branch="y", page="other")
        shown = self.overview_sessions()
        self.assertIn("infra · db", shown)
        self.assertIn("garden · x", shown)
        self.assertNotIn("widgets · y", shown)

    def test_only_app_sessions_get_an_open_link(self):
        self.session(id="local_a", state="running", repo="widgets", branch="a")
        self.session(id="1234-cli", state="running", repo="widgets", branch="b")
        shown = self.overview_sessions()
        self.assertIn("claude://claude.ai/epitaxy/local_a", shown)
        self.assertNotIn("epitaxy/1234-cli", shown)

    def test_sessions_idle_for_a_week_drop(self):
        self.session(id="local_old", state="idle", repo="widgets", branch="old", updated="2020-01-01T00:00")
        self.assertNotIn("widgets · old", self.overview_sessions())


def registry_rows(d):
    return {f: json.load(open(os.path.join(d, "sessions", f))) for f in sorted(os.listdir(os.path.join(d, "sessions")))}


class BriefTest(unittest.TestCase):
    """render.py --brief: a plain-text briefing, nothing written, and findings for rows that contradict live state."""

    def setUp(self):
        self.tmp = tempfile.mkdtemp()
        self.state = os.path.join(self.tmp, "state")
        os.makedirs(self.state)
        shutil.copy(FIXTURE, os.path.join(self.state, "facts.json"))
        self.cfg = os.path.join(self.tmp, "cfg")
        shutil.copytree(EXAMPLE_CONFIG, self.cfg)
        self.page_path = os.path.join(self.cfg, "pages", "example.json")
        with open(self.page_path) as f: self.page = json.load(f)

    def tearDown(self):
        shutil.rmtree(self.tmp)

    def brief(self, *extra):
        with open(self.page_path, "w") as f: json.dump(self.page, f)
        return run("render.py", "example", "--brief", "--config-dir", self.cfg, "--state-dir", self.state, *extra).stdout

    def ago(self, days): return (datetime.date.today() - datetime.timedelta(days=days)).isoformat()

    def block(self, html):
        os.makedirs(os.path.join(self.cfg, "pages", "example"), exist_ok=True)
        with open(os.path.join(self.cfg, "pages", "example", "prod.html"), "w") as f: f.write(html)
        self.page["overview_html"] = ["prod.html"]

    def test_lists_needs_and_open_prs_with_their_state(self):
        out = self.brief()
        self.assertIn("Needs you (1)", out)
        self.assertIn("Review the open widgets PR.", out)
        self.assertIn("infra#7 draft conflict CI fail Migrate database to v2", out)
        self.assertIn("widgets#12 open CI pass", out)

    def test_is_plain_text_and_writes_nothing(self):
        self.page["lede"] = "Fish &amp; <b>chips</b>"
        out = self.brief()
        self.assertIn("Fish & chips", out)
        self.assertNotRegex(out, r"<|&\w+;")
        self.assertEqual(os.listdir(self.state).count("example.html"), 0)
        self.assertNotIn("example.unsorted.json", os.listdir(self.state))

    def test_without_brief_the_html_is_still_written(self):
        run("render.py", "example", "--config-dir", self.cfg, "--state-dir", self.state)
        self.assertIn("example.html", os.listdir(self.state))

    def test_a_conflicting_pr_row_that_does_not_say_so_is_flagged(self):
        self.assertRegex(self.brief(), r"Check \(.*\)[\s\S]*platform: Land the migration PR: infra#7 has merge conflicts")

    def test_a_row_that_says_it_needs_a_rebase_is_not_flagged_for_conflicts(self):
        self.page["threads"][0]["next"] = [{"text": "Rebase the migration, then land it", "pr": "infra#7"}]
        self.assertNotIn("has merge conflicts", self.brief())

    def test_a_row_on_a_finished_task_is_flagged(self):
        self.page["threads"][0]["next"].append({"text": "Old ADR", "task": "cccc3333"})
        self.assertIn("platform: cccc3333 is no longer pending", self.brief())

    def test_a_block_row_checked_days_ago_is_flagged_and_one_from_today_is_not(self):
        self.block(f'<li data-checked="{self.ago(3)}">Prod runs v1</li><li data-checked="{self.ago(0)}">Staging runs v2</li>')
        out = self.brief()
        self.assertIn(f'prod.html: "Prod runs v1" checked {self.ago(3)}, 3d ago', out)
        self.assertNotIn("Staging runs v2", out)

    def test_a_date_in_a_summary_is_labelled_by_the_row_it_sits_in(self):
        self.block(f'<details><summary><b>Error tracker</b> 7 reports open<small data-checked="{self.ago(4)}">checked then</small></summary><p>Body</p></details>')
        self.assertIn(f'prod.html: "Error tracker 7 reports open" checked {self.ago(4)}, 4d ago', self.brief())

    def test_open_prs_no_prose_cites_are_reported(self):
        out = self.brief()
        self.assertIn("1 open PRs no row or prose cites: stray#1", out)
        self.page["lede"] = "Waiting on stray#1."
        self.assertNotIn("no row or prose cites", self.brief())

    def test_old_facts_are_flagged(self):
        self.assertIn("run gather before trusting PR and CI state", self.brief())


class LocalTimeTest(unittest.TestCase):
    def setUp(self):
        self.old_tz = os.environ.get("TZ")
        os.environ["TZ"] = "America/New_York"
        time.tzset()

    def tearDown(self):
        if self.old_tz is None:
            os.environ.pop("TZ", None)
        else:
            os.environ["TZ"] = self.old_tz
        time.tzset()

    def test_an_evening_merge_stays_on_its_local_day(self):
        from localtime import local_date
        self.assertEqual(local_date("2026-11-14T02:46:50Z"), "2026-11-13")
        self.assertEqual(local_date("2026-11-14T05:00:00Z"), "2026-11-14")

    def test_a_task_end_stamp_is_read_in_local_time(self):
        from localtime import local_ymd
        self.assertEqual(local_ymd("20261114T031500Z"), "20261113")
        self.assertEqual(local_ymd(""), "")

    def test_a_day_search_range_carries_the_local_offset_across_dst(self):
        from localtime import day_range, day_start
        self.assertEqual(day_range(datetime.date(2026, 11, 13)), "2026-11-13T00:00:00-05:00..2026-11-13T23:59:59-05:00")
        self.assertEqual(day_range(datetime.date(2026, 7, 4)), "2026-07-04T00:00:00-04:00..2026-07-04T23:59:59-04:00")
        self.assertEqual(day_start(datetime.date(2026, 11, 1)), "2026-11-01T00:00:00-04:00")


class SessionRegistryTest(unittest.TestCase):
    def test_tasks_and_repo_are_stored(self):
        with tempfile.TemporaryDirectory() as d:
            run("sessions.py", "upsert", "--state-dir", d, "--id", "s1", "--tasks", "aaaa1111, bbbb2222", "--repo", "widgets")
            row = registry_rows(d)["s1.json"]
            self.assertEqual((row["tasks"], row["repo"]), (["aaaa1111", "bbbb2222"], "widgets"))

    def test_upsert_merges_fields_clears_page_and_remove_deletes(self):
        with tempfile.TemporaryDirectory() as d:
            run("sessions.py", "upsert", "--state-dir", d, "--id", "s1", "--title", "First", "--state", "running", "--page", "p")
            run("sessions.py", "upsert", "--state-dir", d, "--id", "s1", "--note", "later", "--page", "")
            row = registry_rows(d)["s1.json"]
            self.assertEqual((row["title"], row["state"], row["note"], "page" in row), ("First", "running", "later", False))
            run("sessions.py", "remove", "--state-dir", d, "--id", "s1")
            self.assertEqual(registry_rows(d), {})

    def test_the_old_single_file_registry_moves_over(self):
        with tempfile.TemporaryDirectory() as d:
            with open(os.path.join(d, "sessions.json"), "w") as f: json.dump([{"id": "local_x", "title": "Old"}], f)
            run("sessions.py", "list", "--state-dir", d)
            self.assertEqual(registry_rows(d)["local_x.json"]["title"], "Old")
            self.assertTrue(os.path.exists(os.path.join(d, "sessions.json.migrated")))


class SessionHookTest(unittest.TestCase):
    def hook(self, event, state, payload, host_id=None, entrypoint="claude-desktop"):
        env = {k: v for k, v in os.environ.items() if k not in ("CLAUDE_CODE_HOST_SESSION_ID", "CLAUDE_CODE_ENTRYPOINT")}
        env["CLAUDE_CODE_ENTRYPOINT"] = entrypoint
        if host_id: env["CLAUDE_CODE_HOST_SESSION_ID"] = host_id
        return subprocess.run([sys.executable, os.path.join(SCRIPTS, "session_hook.py"), event, "--state-dir", state],
                              input=json.dumps(payload), capture_output=True, text=True, env=env)

    def repo(self, root):
        r = os.path.join(root, "widgets")
        for cmd in (["init", "-q", "-b", "cache-ttl", r], ["-C", r, "remote", "add", "origin", "git@github.com:acme/widgets.git"]):
            subprocess.run(["git", *cmd], check=True, capture_output=True)
        return r

    def test_start_logs_facts_under_the_app_id_and_end_marks_idle(self):
        with tempfile.TemporaryDirectory() as d:
            cwd, state = self.repo(d), os.path.join(d, "state")
            p = self.hook("start", state, {"session_id": "cli-1", "cwd": cwd}, host_id="local_abc")
            self.assertEqual(p.returncode, 0, p.stderr)
            row = registry_rows(state)["local_abc.json"]
            self.assertEqual((row["repo"], row["branch"], row["state"], "page" in row), ("widgets", "cache-ttl", "running", False))
            self.hook("start", state, {"session_id": "cli-2", "cwd": cwd, "source": "clear"}, host_id="local_abc")
            self.assertEqual(list(registry_rows(state)), ["local_abc.json"], "a /clear keeps one row per app session")
            self.assertEqual(registry_rows(state)["local_abc.json"]["cli"], "cli-2")
            self.hook("end", state, {"session_id": "cli-2"}, host_id="local_abc")
            self.assertEqual(registry_rows(state)["local_abc.json"]["state"], "idle")

    def test_a_claude_run_inside_a_desktop_session_leaves_its_row_alone(self):
        with tempfile.TemporaryDirectory() as d:
            cwd, state = self.repo(d), os.path.join(d, "state")
            self.hook("start", state, {"session_id": "cli-1", "cwd": cwd, "source": "startup"}, host_id="local_abc")
            self.hook("start", state, {"session_id": "nested", "cwd": d, "source": "startup"}, host_id="local_abc")
            self.hook("end", state, {"session_id": "nested"}, host_id="local_abc")
            row = registry_rows(state)["local_abc.json"]
            self.assertEqual((row["cwd"], row["state"], row["cli"]), (cwd, "running", "cli-1"))
            self.assertEqual(list(registry_rows(state)), ["local_abc.json"])

    def test_moving_into_a_repo_updates_the_row(self):
        with tempfile.TemporaryDirectory() as d:
            cwd, state = self.repo(d), os.path.join(d, "state")
            self.hook("start", state, {"session_id": "cli-1", "cwd": d}, host_id="local_abc")
            row = registry_rows(state)["local_abc.json"]
            self.assertEqual((row["cwd"], row["repo"], row["branch"]), (d, "", ""))
            p = self.hook("cwd", state, {"session_id": "cli-1", "old_cwd": d, "new_cwd": cwd}, host_id="local_abc")
            self.assertEqual(p.returncode, 0, p.stderr)
            row = registry_rows(state)["local_abc.json"]
            self.assertEqual((row["cwd"], row["repo"], row["branch"], row["state"]), (cwd, "widgets", "cache-ttl", "running"))
            self.hook("cwd", state, {"session_id": "nested", "old_cwd": cwd, "new_cwd": d}, host_id="local_abc")
            self.assertEqual(registry_rows(state)["local_abc.json"]["cwd"], cwd, "a nested run's cd leaves the row alone")

    def test_headless_runs_are_not_logged(self):
        with tempfile.TemporaryDirectory() as d:
            state = os.path.join(d, "state")
            self.hook("start", state, {"session_id": "worker", "cwd": self.repo(d)}, entrypoint="sdk-cli")
            self.assertFalse(os.path.exists(os.path.join(state, "sessions")) and os.listdir(os.path.join(state, "sessions")))

    def test_plain_cli_sessions_use_their_own_id(self):
        with tempfile.TemporaryDirectory() as d:
            state = os.path.join(d, "state")
            self.hook("start", state, {"session_id": "cli-9", "cwd": self.repo(d)}, entrypoint="cli")
            self.assertIn("cli-9.json", registry_rows(state))

    def test_a_broken_input_never_fails_the_session(self):
        with tempfile.TemporaryDirectory() as d:
            p = subprocess.run([sys.executable, os.path.join(SCRIPTS, "session_hook.py"), "start", "--state-dir", d], input="not json", capture_output=True, text=True)
            self.assertEqual((p.returncode, p.stdout, p.stderr), (0, "", ""))


class GatherArgsTest(unittest.TestCase):
    def test_missing_github_user_fails_before_any_network_call(self):
        with tempfile.TemporaryDirectory() as d:
            p = run("gather.py", "--config-dir", d, "--state-dir", d, check=False)
            self.assertNotEqual(p.returncode, 0)
            self.assertIn("no GitHub user", p.stderr + p.stdout)


class SkiftBackendTest(unittest.TestCase):
    """The skift backend gathers open nodes through the `skift` CLI. Fake `skift` and `gh` stand in on PATH."""

    PAGES = {"": {"nodes": [
        {"reference": "widgets#3", "title": "Tune the cache", "labels": ["cache"], "priority": "p1", "body": "Measure first."},
        {"reference": "garden.beds#12", "title": "Water the plants", "priority": "p3"}], "next_page_token": "t2"},
        "t2": {"nodes": [{"reference": "widgets#4", "title": "Back up v1", "priority": "p2"}]}}

    def setUp(self):
        self.tmp = tempfile.mkdtemp()
        self.bin = os.path.join(self.tmp, "bin")
        os.makedirs(self.bin)
        self.stub("skift", f"""import json, sys
a = sys.argv[1:]
assert a[:2] == ["node", "list"] and "--status" in a and a[a.index("--status") + 1] == "open", a
print(json.dumps({self.PAGES!r}[a[a.index("--page-token") + 1] if "--page-token" in a else ""]))""")
        self.stub("gh", """import json, re, sys
q = sys.argv[-1]
print(json.dumps({"data": {k: {"issueCount": 0, "nodes": []} for k in re.findall(r"(\\w+): search", q)}}))""")

    def tearDown(self):
        shutil.rmtree(self.tmp)

    def stub(self, name, body):
        path = os.path.join(self.bin, name)
        with open(path, "w") as f: f.write(f"#!{sys.executable}\n{body}\n")
        os.chmod(path, 0o755)

    def gather(self, backend="skift", path=None):
        env = {**os.environ, "PATH": path or self.bin + os.pathsep + os.environ["PATH"]}
        p = subprocess.run([sys.executable, os.path.join(SCRIPTS, "gather.py"), "--github-user", "u", "--config-dir", self.tmp,
                            "--state-dir", self.tmp, "--task-backend", backend], capture_output=True, text=True, env=env)
        self.assertEqual(p.returncode, 0, p.stderr)
        with open(os.path.join(self.tmp, "facts.json")) as f: return json.load(f)

    def test_open_nodes_across_pages_become_pending_tasks_keyed_by_reference(self):
        facts = self.gather()
        self.assertEqual(facts["task_backend"], "skift")
        by = {t["id8"]: t for t in facts["tasks"]}
        self.assertEqual(sorted(by), ["garden.beds#12", "widgets#3", "widgets#4"])
        t = by["widgets#3"]
        self.assertEqual((t["project"], t["tags"], t["desc"], t["status"], t["annotations"]),
                         ("widgets", ["cache"], "Tune the cache", "pending", ["Measure first."]))
        self.assertGreater(t["urgency"], by["widgets#4"]["urgency"])
        self.assertEqual(by["garden.beds#12"]["project"], "garden.beds")

    def test_none_backend_never_runs_skift(self):
        self.assertEqual(self.gather("none")["tasks"], [])

    def test_a_missing_skift_gathers_no_tasks(self):
        os.remove(os.path.join(self.bin, "skift"))
        self.assertEqual(self.gather(path=self.bin)["tasks"], [])

    def test_a_page_renders_with_node_references(self):
        self.gather()
        cfg = os.path.join(self.tmp, "cfg")
        os.makedirs(os.path.join(cfg, "pages", "p"))
        page = {"id": "p", "title": "P", "threads": [{"id": "w", "title": "Widgets", "status": "now", "goal": "g",
                "next": [{"text": "Tune it", "task": "widgets#3"}], "match": {"task_projects": ["widgets"]}}]}
        with open(os.path.join(cfg, "pages", "p.json"), "w") as f: json.dump(page, f)
        out = os.path.join(self.tmp, "out.html")
        run("render.py", "p", "--config-dir", cfg, "--state-dir", self.tmp, "--out", out)
        with open(out) as f: html = f.read()
        self.assertIn('data-t="widgets#3"', html)
        self.assertIn("skift node references", html)
        blob = html.split('<script id="inflight-data" type="application/json">')[1].split("</script>")[0]
        popup = {t["uuid"]: t for t in json.loads(blob)["tasks"]}
        self.assertEqual(popup["widgets#3"]["annotations"], ["Measure first."])


if __name__ == "__main__":
    unittest.main()
