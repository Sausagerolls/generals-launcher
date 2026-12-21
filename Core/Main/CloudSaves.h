// Keeps the Save folder in step with a folder that iCloud syncs between devices.
//
// Rules: a save is never lost. If two devices made different saves with the same file name
// (the game numbers them from 00000000.sav on each device), both are kept, one under a new
// number. A save is deleted on other devices only when a device records that the player
// deleted exactly that version; a file that is just absent is never a reason to delete.
#pragma once

#include <cstdint>
#include <filesystem>
#include <functional>
#include <map>
#include <string>

class CloudSaveSync
{
public:
	// The state file remembers what both sides held after the last sync.
	CloudSaveSync(std::filesystem::path local, std::filesystem::path cloud, std::filesystem::path state);

	// Called for each cloud file; false means "not downloaded yet, leave it for the next round".
	std::function<bool(const std::filesystem::path &)> isReady;

	// Returns the number of files changed on either side. Unless 'final' is set, a save written
	// in the last few seconds is left alone, because the game may still be writing it.
	int sync(bool final);

private:
	struct Cached { std::filesystem::file_time_type time; std::uintmax_t size; std::string hash; };
	using Listing = std::map<std::string, std::string>; // file name -> content hash, "" = not usable now

	Listing list(const std::filesystem::path &dir, bool isCloud, bool final);
	std::string hashOf(const std::filesystem::path &file);
	std::string freeName(const Listing &a, const Listing &b) const;
	void readState();
	void writeState() const;

	std::filesystem::path m_local, m_cloud, m_state;
	std::map<std::string, std::string> m_base;
	std::map<std::string, Cached> m_cache;
};

#if defined(__APPLE__)
// Starts syncing in the background if the app was built with an iCloud container.
void CloudSaves_Start(const char *settingsLeaf, const char *cloudFolder);
// Syncs once and waits for it: when the app goes to the background and when the game ends.
void CloudSaves_SyncNow();
#endif
