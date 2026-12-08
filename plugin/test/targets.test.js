const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const test = require("node:test");

const plist = require("@expo/plist").default;
const { syncTargets } = require("../src/targets");

const TARGETS = ["DeviceActivityMonitor", "ShieldAction", "ShieldConfiguration"];

function project() {
  return fs.mkdtempSync(path.join(os.tmpdir(), "app-blocker-"));
}

test("writes build-ready extension sources with the app group", () => {
  const root = project();
  syncTargets(root, {
    appGroup: "group.test.blocker",
    shield: { title: 'Say "hi"', backgroundColor: "#F5F1E8", primaryButtonColor: "#F2B544" },
  });

  for (const name of TARGETS) {
    const dir = path.join(root, "targets", name);
    const files = fs.readdirSync(dir);
    assert.ok(files.includes("AppBlockerStore.swift"), `${name} gets the shared store`);
    assert.ok(files.includes("AppBlockerLogic.swift"), `${name} gets the shared logic`);
    for (const file of files.filter((f) => f.endsWith(".swift"))) {
      assert.doesNotMatch(fs.readFileSync(path.join(dir, file), "utf8"), /_PLACEHOLDER/, `${name}/${file}`);
    }
    const info = plist.parse(fs.readFileSync(path.join(dir, "Info.plist"), "utf8"));
    assert.equal(info.AppBlockerAppGroup, "group.test.blocker");
    assert.ok(info.NSExtension?.NSExtensionPointIdentifier, `${name} keeps its extension point`);
  }

  const shield = fs.readFileSync(path.join(root, "targets/ShieldConfiguration/ShieldConfigurationExtension.swift"), "utf8");
  assert.match(shield, /"Say \\"hi\\""/);
  assert.match(shield, /backgroundColor: UIColor\? = UIColor\(red: 0\.961/);

  const action = fs.readFileSync(path.join(root, "targets/ShieldAction/ShieldActionExtension.swift"), "utf8");
  assert.match(action, /notificationLink = "\/unlock"/);
});

test("keeps existing Info.plist keys and replaces stale swift files", () => {
  const root = project();
  const dir = path.join(root, "targets", "ShieldAction");
  fs.mkdirSync(dir, { recursive: true });
  fs.writeFileSync(path.join(dir, "Old.swift"), "// stale");
  fs.writeFileSync(path.join(dir, "Info.plist"), plist.build({ Custom: "kept", NSExtension: { NSExtensionPointIdentifier: "x" } }));

  syncTargets(root, { appGroup: "group.test.blocker" });

  assert.ok(!fs.existsSync(path.join(dir, "Old.swift")));
  const info = plist.parse(fs.readFileSync(path.join(dir, "Info.plist"), "utf8"));
  assert.equal(info.Custom, "kept");
  assert.equal(info.AppBlockerAppGroup, "group.test.blocker");
});

test("rejects invalid colors", () => {
  assert.throws(() => syncTargets(project(), { appGroup: "g", shield: { titleColor: "red" } }), /Invalid color/);
});
