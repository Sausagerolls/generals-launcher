// c++ -std=c++20 -I Core/Main Core/Main/CloudSaves.cpp Core/Main/tests/CloudSavesTest.cpp -o t && ./t
#include "CloudSaves.h"
#include <cstdio>
#include <cstdlib>
#include <fstream>
#include <sstream>
#include <unistd.h>
namespace fs = std::filesystem;
static fs::path root;
static int failures = 0;
#define CHECK(x) do { if (!(x)) { printf("FAILED line %d: %s\n", __LINE__, #x); ++failures; } } while (0)

static void put(const fs::path &p, const std::string &text) { fs::create_directories(p.parent_path()); std::ofstream(p) << text; }
static std::string get(const fs::path &p) { std::ifstream in(p); std::stringstream s; s << in.rdbuf(); return s.str(); }
static int count(const fs::path &dir) { int n = 0; for (auto &e : fs::directory_iterator(dir)) n += e.path().extension() == ".sav"; return n; }

struct Device {
	fs::path save;
	CloudSaveSync sync;
	explicit Device(const char *name) : save(root / name / "Save"), sync(save, root / "cloud", root / name / "state", "G ") { fs::create_directories(save); }
};
static void fresh() { fs::remove_all(root); fs::create_directories(root); }

int main()
{
	char dir[] = "/tmp/cloudsavesXXXXXX";
	root = mkdtemp(dir);

	{ fresh(); Device a("a"), b("b");                       // new save travels, then an update
	  put(a.save / "00000000.sav", "one"); a.sync.sync(true); b.sync.sync(true);
	  CHECK(get(b.save / "00000000.sav") == "one");
	  put(b.save / "00000000.sav", "one, further"); b.sync.sync(true); a.sync.sync(true);
	  CHECK(get(a.save / "00000000.sav") == "one, further"); CHECK(count(a.save) == 1);
	  CHECK(a.sync.sync(true) == 0 && b.sync.sync(true) == 0); }

	{ fresh(); Device a("a"), b("b");                       // same name, different saves: keep both
	  put(a.save / "00000000.sav", "ipad"); put(b.save / "00000000.sav", "mac");
	  a.sync.sync(true); b.sync.sync(true); a.sync.sync(true);
	  CHECK(count(a.save) == 2 && count(b.save) == 2);
	  CHECK(get(a.save / "00000000.sav") == "ipad" && get(a.save / "00000001.sav") == "mac");
	  CHECK(get(b.save / "00000001.sav") == "mac"); }

	{ fresh(); Device a("a"), b("b");                       // both changed a synced save
	  put(a.save / "00000000.sav", "start"); a.sync.sync(true); b.sync.sync(true);
	  put(a.save / "00000000.sav", "a went on"); put(b.save / "00000000.sav", "b went on too");
	  a.sync.sync(true); b.sync.sync(true); a.sync.sync(true);
	  CHECK(count(a.save) == 2 && count(b.save) == 2); }

	{ fresh(); Device a("a"), b("b");                       // a deletion travels
	  put(a.save / "00000000.sav", "old"); a.sync.sync(true); b.sync.sync(true);
	  fs::remove(a.save / "00000000.sav"); a.sync.sync(true); b.sync.sync(true); a.sync.sync(true);
	  CHECK(count(a.save) == 0 && count(b.save) == 0 && count(root / "cloud") == 0);
	  put(a.save / "00000000.sav", "new"); a.sync.sync(true); b.sync.sync(true);
	  CHECK(get(b.save / "00000000.sav") == "new"); }

	{ fresh(); Device a("a"), b("b");                       // the record arrives late, after a re-upload
	  put(a.save / "00000000.sav", "old"); a.sync.sync(true); b.sync.sync(true);
	  fs::remove(a.save / "00000000.sav"); a.sync.sync(true);
	  fs::path mark; for (auto &e : fs::directory_iterator(root / "cloud")) if (e.path().extension() == ".deleted") mark = e.path();
	  CHECK(!mark.empty()); fs::rename(mark, root / "held"); b.sync.sync(true);
	  CHECK(count(root / "cloud") == 1); fs::rename(root / "held", mark);
	  a.sync.sync(true); b.sync.sync(true); a.sync.sync(true); b.sync.sync(true);
	  CHECK(count(a.save) == 0 && count(b.save) == 0 && count(root / "cloud") == 0);
	  put(a.save / "00000000.sav", "old"); a.sync.sync(true); b.sync.sync(true); // player puts it back
	  CHECK(count(a.save) == 1 && get(b.save / "00000000.sav") == "old"); }

	{ fresh(); Device a("a");                               // the other game's saves are not touched
	  put(root / "cloud" / "Zero Hour 00000000.sav", "zh"); a.sync.sync(true);
	  CHECK(count(a.save) == 0 && count(root / "cloud") == 1);
	  for (auto &e : fs::directory_iterator(root / "cloud")) CHECK(!e.is_directory()); }

	{ fresh(); Device a("a"), b("b");                       // deleted here, played on there: keep it
	  put(a.save / "00000000.sav", "old"); a.sync.sync(true); b.sync.sync(true);
	  put(b.save / "00000000.sav", "played on"); b.sync.sync(true);
	  fs::remove(a.save / "00000000.sav"); a.sync.sync(true);
	  CHECK(get(a.save / "00000000.sav") == "played on"); }

	{ fresh(); Device a("a");                               // empty cloud (other account) deletes nothing
	  put(a.save / "00000000.sav", "mine"); a.sync.sync(true);
	  fs::remove_all(root / "cloud"); a.sync.sync(true);
	  CHECK(count(a.save) == 1 && count(root / "cloud") == 1); }

	{ fresh(); { Device a("a"); put(a.save / "00000000.sav", "mine"); a.sync.sync(true); }
	  fs::remove_all(root / "a" / "Save");                    // reset install gets its saves back
	  CloudSaveSync again(root / "a" / "Save", root / "cloud", root / "a" / "state", "G "); again.sync(true);
	  CHECK(get(root / "a" / "Save" / "00000000.sav") == "mine" && count(root / "cloud") == 1); }

	{ fresh(); Device a("a"), b("b");                       // not downloaded yet: wait, change nothing
	  put(a.save / "00000000.sav", "ipad"); a.sync.sync(true);
	  put(b.save / "00000000.sav", "mac"); b.sync.isReady = [](const fs::path &) { return false; };
	  CHECK(b.sync.sync(true) == 0 && get(b.save / "00000000.sav") == "mac");
	  put(b.save / "00000005.sav", "fresh"); CHECK(b.sync.sync(false) == 0); // still settling
	  put(root / "cloud" / ".G 00000007.sav.icloud", "x"); fs::remove(b.save / "00000005.sav");
	  put(b.save / "00000007.sav", "local seven"); CHECK(b.sync.sync(true) == 0); }

	fs::remove_all(root);
	printf(failures ? "%d failed\n" : "all cloud save tests passed\n", failures);
	return failures != 0;
}
