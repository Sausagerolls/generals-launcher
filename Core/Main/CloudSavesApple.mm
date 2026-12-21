#include "CloudSaves.h"

#import <Foundation/Foundation.h>
#include <TargetConditionals.h>
#if TARGET_OS_IPHONE
#import <UIKit/UIKit.h>
#endif

#include <cstdlib>
#include <memory>
#include <mutex>

static std::mutex s_mutex;
static std::unique_ptr<CloudSaveSync> s_sync;
static dispatch_source_t s_timer;
static NSString *s_leaf, *s_prefix;

// The app's iCloud folder, or nil when iCloud is off, signed out or not set up for this app.
static NSURL *cloudDocuments()
{
	NSString *container = [NSBundle.mainBundle objectForInfoDictionaryKey:@"GXCloudContainer"];
	const char *override = getenv("GX_CLOUD_CONTAINER");
	if (override != nullptr)
		container = @(override);
	if (container.length == 0)
		return nil;
	NSFileManager *files = NSFileManager.defaultManager;
#if TARGET_OS_IPHONE
	if (files.ubiquityIdentityToken == nil)
		return nil;
	return [[files URLForUbiquityContainerIdentifier:container] URLByAppendingPathComponent:@"Documents"];
#else
	// The Mac app is not sandboxed and reads the folder directly, so it needs no provisioning
	// profile. macOS creates the folder once the iPhone or iPad app has used iCloud.
	NSString *name = [container stringByReplacingOccurrencesOfString:@"." withString:@"~"];
	NSURL *root = [[files.homeDirectoryForCurrentUser URLByAppendingPathComponent:@"Library/Mobile Documents"]
		URLByAppendingPathComponent:name];
	return [files fileExistsAtPath:root.path] ? [root URLByAppendingPathComponent:@"Documents"] : nil;
#endif
}

static bool isDownloaded(const std::filesystem::path &path)
{
	NSURL *url = [NSURL fileURLWithPath:@(path.c_str())];
	NSString *status = nil;
	[url getResourceValue:&status forKey:NSURLUbiquitousItemDownloadingStatusKey error:nil];
	if (status == nil && [NSFileManager.defaultManager fileExistsAtPath:url.path])
		return true;
	if ([status isEqualToString:NSURLUbiquitousItemDownloadingStatusCurrent])
		return true;
	[NSFileManager.defaultManager startDownloadingUbiquitousItemAtURL:url error:nil];
	return false;
}

// Two devices uploading one name at the same moment leaves a hidden conflict version. Give each
// its own file; the next pass hands them to every device.
static void keepConflictVersions(NSURL *folder)
{
	NSFileManager *files = NSFileManager.defaultManager;
	for (NSURL *url in [files contentsOfDirectoryAtURL:folder includingPropertiesForKeys:nil options:0 error:nil]) {
		if ([url.pathExtension caseInsensitiveCompare:@"sav"] != NSOrderedSame || ![url.lastPathComponent hasPrefix:s_prefix])
			continue;
		for (NSFileVersion *version in [NSFileVersion unresolvedConflictVersionsOfItemAtURL:url]) {
			NSURL *copy = nil;
			for (int i = 0; copy == nil || [files fileExistsAtPath:copy.path]; ++i)
				copy = [folder URLByAppendingPathComponent:[NSString stringWithFormat:@"%@%08d.sav", s_prefix, 90000000 + i]];
			if ([version replaceItemAtURL:copy options:0 error:nil])
				version.resolved = YES;
		}
	}
}

static void syncOnce(bool final)
{
	std::lock_guard<std::mutex> lock(s_mutex);
	@autoreleasepool {
		if (s_leaf == nil)
			return;
		NSURL *documents = cloudDocuments();
		if (documents == nil)
			return;
		NSURL *cloud = documents;
		if (!s_sync) {
			NSString *data = [NSHomeDirectory() stringByAppendingPathComponent:
				[@"Library/Application Support/GeneralsX" stringByAppendingPathComponent:s_leaf]];
			s_sync = std::make_unique<CloudSaveSync>(
				[data stringByAppendingPathComponent:@"Save"].fileSystemRepresentation,
				cloud.fileSystemRepresentation,
				[data stringByAppendingPathComponent:@"CloudSaves.state"].fileSystemRepresentation,
				s_prefix.UTF8String);
			s_sync->isReady = isDownloaded;
			fprintf(stderr, "INFO: cloud saves: syncing with %s\n", cloud.fileSystemRepresentation);
		}
		keepConflictVersions(cloud);
		try {
			const int changes = s_sync->sync(final);
			if (changes > 0)
				fprintf(stderr, "INFO: cloud saves: %d file(s) updated\n", changes);
		} catch (const std::exception &error) {
			fprintf(stderr, "WARNING: cloud saves: %s\n", error.what());
		}
	}
}

void CloudSaves_Start(const char *settingsLeaf, const char *cloudPrefix)
{
	{
		std::lock_guard<std::mutex> lock(s_mutex);
		s_leaf = @(settingsLeaf);
		s_prefix = @(cloudPrefix);
	}
	dispatch_queue_t queue = dispatch_queue_create("cloud-saves", dispatch_queue_attr_make_with_qos_class(
		DISPATCH_QUEUE_SERIAL, QOS_CLASS_UTILITY, 0));
	s_timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, queue);
	dispatch_source_set_timer(s_timer, DISPATCH_TIME_NOW, 15 * NSEC_PER_SEC, 2 * NSEC_PER_SEC);
	dispatch_source_set_event_handler(s_timer, ^{ syncOnce(false); });
	dispatch_resume(s_timer);
}

void CloudSaves_SyncNow()
{
#if TARGET_OS_IPHONE
	// The system suspends the app soon after this returns; ask for time to finish the copy.
	UIApplication *app = UIApplication.sharedApplication;
	__block UIBackgroundTaskIdentifier task = [app beginBackgroundTaskWithExpirationHandler:^{
		[app endBackgroundTask:task];
		task = UIBackgroundTaskInvalid;
	}];
	dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
		syncOnce(true);
		dispatch_async(dispatch_get_main_queue(), ^{
			if (task != UIBackgroundTaskInvalid)
				[app endBackgroundTask:task];
			task = UIBackgroundTaskInvalid;
		});
	});
#else
	syncOnce(true);
#endif
}
