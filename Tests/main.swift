// Tests for Sources/Core.swift. Run with ./test.sh
import Foundation

var failures = 0
func check(_ ok: Bool, _ name: String) {
    if !ok { failures += 1; print("FAIL: \(name)") }
}

let c = Config()
func web(_ url: String, _ title: String = "Page") -> Screen {
    Screen(app: "Safari", bundleID: "com.apple.Safari", title: title, url: url)
}
func isBad(_ v: Verdict?) -> Bool { if case .distraction = v { return true }; return false }
func isOK(_ v: Verdict?) -> Bool { if case .ok = v { return true }; return false }

check(isBad(localVerdict(web("https://www.netflix.com/browse"), c)), "blocked subdomain")
check(localVerdict(web("https://notnetflix.com/"), c) == nil, "suffix needs a dot boundary")
check(localVerdict(web("https://dropbox.com/"), c) == nil, "x.com does not match dropbox.com")
check(isOK(localVerdict(web("https://community.st.com/t5/x"), c)), "allowed site")
check(localVerdict(web("https://www.youtube.com/watch?v=1"), c) == nil, "youtube goes to Claude")
check(isOK(localVerdict(web("", "Start Page"), c)), "empty tab")
check(isPrivate(web("https://netbanking.hdfcbank.com/x"), c), "bank is private")
check(web("https://a.com/p?token=secret#frag").safeURL == "a.com/p", "query and fragment dropped")
check(!buildPrompt(task: "t", screen: web("https://a.com/p?token=secret"), config: c).contains("secret"), "no query in prompt")
check(web("", "(3) Inbox").cleanTitle == "Inbox", "unread counter stripped")
check(web("", "⠂ Build").cleanTitle == "Build", "spinner stripped")

check(isBad(parseVerdict("```json\n{\"distraction\": true, \"reason\": \"sport\"}\n```")), "fenced JSON")
check(isOK(parseVerdict("{\"distraction\": false, \"reason\": \"docs\"}")), "on task JSON")
check(parseVerdict("I think so") == .unknown("unreadable reply from Claude"), "garbage reply")
check(parseVerdict("") == .unknown("unreadable reply from Claude"), "empty reply")

let bad = Verdict.distraction("sport"), good = Verdict.ok("docs"), wait = Verdict.unknown("asking")
var s = Session(task: "t", minutes: 1)
func step(_ v: Verdict?, away: Bool = false) -> Event { s.tick(dt: 1, verdict: v, screen: web("https://a.com"), away: away, grace: 3) }

check(step(good) == .none && s.remaining == 59, "counts down")
check(step(bad) == .none && step(bad) == .none, "grace period")
check(step(bad) == .paused && s.phase == .distracted, "pauses after grace")
let frozen = s.remaining
_ = step(bad); _ = step(wait)
check(s.remaining == frozen && s.phase == .distracted, "stays paused, also while unjudged")
check(step(good) == .resumed && s.phase == .running, "resumes on a valid screen")
check(s.distractions.count == 1 && s.distractions[0].seconds == 3, "distraction time recorded")

_ = step(bad); _ = step(good); _ = step(bad); _ = step(bad)
check(s.phase == .running, "grace resets after a valid screen")
_ = step(good)

var before = s.remaining
check(step(good, away: true) == .paused && s.remaining == before, "locked screen pauses")
check(step(good) == .resumed, "unlock resumes")

s.togglePause(); before = s.remaining
check(step(good) == .none && s.remaining == before && s.phase == .manual, "manual pause is not auto-resumed")
s.togglePause()

for _ in 0..<3 { _ = step(bad) }
s.allowCurrent()
check(s.phase == .running && s.distractions.count == 1, "false alarm removed")

var event = Event.none
for _ in 0..<100 where event != .finished { event = step(good) }
check(event == .finished && s.remaining == 0 && s.phase == .finished, "finishes")
check(step(good) == .none, "nothing after finish")

var p = Session(task: "t", minutes: 10)
func run(_ n: Int, away: Bool = false) { for _ in 0..<n { _ = p.tick(dt: 1, verdict: good, screen: nil, away: away, grace: 3) } }
run(100); p.seen(ago: 0); run(120)
p.leftDesk()
check(p.remaining == 500, "idle time given back after leaving")
p.leftDesk()
check(p.remaining == 500, "given back only once")
run(5, away: true)
check(p.remaining == 500 && p.phase == .away, "stays paused while away")
run(50); p.seen(ago: 20); p.leftDesk()
check(p.remaining == 470, "only time since the last sign of presence")

var old = try! JSONSerialization.jsonObject(with: JSONEncoder().encode(Config())) as! [String: Any]
check(old["awayAfterSeconds"] as? Double == 120, "new config has the away setting")
old["awayAfterSeconds"] = nil
old["model"] = "mine"
let loaded = try? JSONDecoder().decode(Config.self, from: JSONSerialization.data(withJSONObject: old))
check(loaded?.model == "mine" && loaded?.awayAfterSeconds == nil, "older config still loads")
check(record(p, claudeCalls: 7).claudeCalls == 7, "call count recorded")

let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
let file = dir.appendingPathComponent("log.jsonl")
try! appendRecord(record(s, claudeCalls: 0), to: file)
try! appendRecord(record(s, claudeCalls: 0), to: file)
let lines = try! String(contentsOf: file, encoding: .utf8).split(separator: "\n")
check(lines.count == 2, "log appends")
check((try? JSONDecoder().decode(SessionRecord.self, from: Data(lines[0].utf8)))?.completed == true, "log decodes")
try! FileManager.default.removeItem(at: dir)

print(failures == 0 ? "All tests passed" : "\(failures) failed")
exit(failures == 0 ? 0 : 1)
