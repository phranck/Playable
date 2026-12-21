//
//  Created by Frank Gregor on 19.09.26.
//  Copyright © 2026 LAYERED. All rights reserved.
//

NS_ASSUME_NONNULL_BEGIN

/**
 Everything that decides which backend the app talks to, and what it needs to talk to it.

 The compiler decides which of the two it is, and there is no setting anywhere that changes either. A
 Debug build talks to staging and anything that ships talks to production. An optimised build meant
 for trying the app out is the third case, and `Scripts/install-staging-build.sh` makes it: it builds
 the Release configuration with `PODLIVE_STAGING` defined, which points that one build at staging and
 leaves everything else as it was.

 `Parse.plist` carries the credentials for both:

     <dict>
         <key>Backends</key>
         <array>
             <dict>…staging…</dict>
             <dict>…production…</dict>
         </array>
     </dict>

 Each backend holds a `ParseApplicationId`, a `ParseClientKey` and a `ParseServerUrl`. Staging comes
 first, production second. The file is not in the repository, because those are credentials for a
 public backend.

 A build without the file answers nil to all three and says so in the log rather than failing quietly.
 A file still carrying the older shape, where the root is the array of backends alone, is read the
 same way, because the two entries are in the same order either way.
 */
@interface LWBackendSwitch : NSObject

/// The application id of the backend this build talks to, or nil where Parse.plist is missing or wrong.
@property (class, nonatomic, readonly, nullable) NSString *applicationId;

/// Its client key, which is what a LiveQuery connection is checked against as well.
@property (class, nonatomic, readonly, nullable) NSString *clientKey;

/// Its address, with the `/parse` mount on the end, as Parse.plist carries it.
@property (class, nonatomic, readonly, nullable) NSString *serverUrl;

/// YES whilst this build talks to staging.
@property (class, nonatomic, readonly) BOOL isStaging;

@end

NS_ASSUME_NONNULL_END
