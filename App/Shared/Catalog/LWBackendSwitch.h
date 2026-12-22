//
//  Created by Frank Gregor on 19.09.26.
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/**
 Everything that decides which backend the app talks to, and what it needs to talk to it.

 On iPhone, `Backends` must contain exactly one entry. In both Debug and Release, the bundle
 identifier determines the only permitted server. Playable (`work.layered.playable-ios`) requires
 `https://parse-server.podlive.eu/parse`. Playable Test (`work.layered.playable-ios.staging`)
 requires `https://parse-server-staging.podlive.eu/parse`. An unknown identifier or an invalid
 entry leaves the app offline. Simulator previews and tests stay offline.

 The Mac uses two entries.
 On the Mac, Debug talks to staging and Release talks to production. An optimized build meant
 for trying the app out is the third case, and `Scripts/install-staging-build.sh` makes it: it builds
 the Release configuration with `PODLIVE_STAGING` defined, which points that one build at staging and
 leaves everything else as it was.

 The Mac `Parse.plist` has this structure:

     <dict>
         <key>Backends</key>
         <array>
             <dict>…staging…</dict>
             <dict>…production…</dict>
         </array>
     </dict>

 Each backend holds a `ParseApplicationId`, a `ParseClientKey` and a `ParseServerUrl`.
 Only the Mac accepts a legacy file with the array at its root. Git ignores the credentials.
 A build without a usable configuration returns `nil` for all three fields.
 */
@interface LWBackendSwitch : NSObject

/// The application id of the backend this build talks to, or nil where Parse.plist is missing or wrong.
@property (class, nonatomic, readonly, nullable) NSString *applicationId;

/// Its client key, which is what a LiveQuery connection is checked against as well.
@property (class, nonatomic, readonly, nullable) NSString *clientKey;

/// Its address, with the `/parse` mount on the end, as Parse.plist carries it.
@property (class, nonatomic, readonly, nullable) NSString *serverUrl;

/// `YES` for Playable Test with a valid staging entry, Mac Debug or Mac builds with `PODLIVE_STAGING`.
@property (class, nonatomic, readonly) BOOL isStaging;

@end

NS_ASSUME_NONNULL_END
