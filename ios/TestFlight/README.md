# Deep on TestFlight

TestFlight lets testers install Deep from a link, with no computer, Developer Mode or weekly refresh. It needs the Apple Developer Program (99 USD a year). Everything below happens in a web browser, so a Windows PC is enough. GitHub Actions builds, signs and uploads Deep (`.github/workflows/testflight.yml`), so no Mac is needed.

The TestFlight build is the same single app as Deep Personal, named **Deep**. It leaves out the sideloading screens (checking GitHub for builds, the SideStore link, the seven-day renewal warning). Widgets, Live Activities and Screen Time blocking aren't in it yet: they need App Groups, extensions and, for blocking, a separate entitlement request to Apple.

Until the steps below are done, the workflow only checks that this build compiles.

## One-time setup

1. **Enroll.** At https://developer.apple.com/programs/enroll/ sign in with your Apple Account. It needs two-factor authentication. Enroll as an individual using your legal name, which App Store and TestFlight show as the developer. Pay, then wait for Apple's confirmation email.
2. **Note your Team ID.** At https://developer.apple.com/account, open **Membership details** and copy the **Team ID** (10 characters).
3. **Register the app's ID.** Open **Certificates, Identifiers & Profiles → Identifiers → +**, then **App IDs → App**. Enter the description "Deep" and the explicit Bundle ID `dev.deepfocus.app`, or your own if that one is taken. Leave capabilities as they are, then Register.
4. **Create the app.** At https://appstoreconnect.apple.com open **Apps → + → New App**:
   - Platform: iOS.
   - Name: Deep. If the name is taken, try something like "Deep: Focus Journal". The name on your Home Screen stays "Deep".
   - Bundle ID: the one from step 3.
   - SKU: anything, such as `deep`.
5. **Create an API key for GitHub.** In App Store Connect open **Users and Access → Integrations → App Store Connect API → Team Keys → +**.
   - Name it "GitHub Actions" with **Admin** access. Admin lets it create the signing certificate and profile itself.
   - Download the `.p8` file. Apple lets you download it only once.
   - Copy the **Key ID**, and the **Issuer ID** shown above the list.
6. **Give GitHub the key.** In this repository open **Settings → Secrets and variables → Actions**.
   - Under **Secrets**, add:
     - `APP_STORE_CONNECT_KEY_ID`: the Key ID.
     - `APP_STORE_CONNECT_ISSUER_ID`: the Issuer ID.
     - `APP_STORE_CONNECT_KEY`: the whole `.p8` file. To copy it on Windows, run this in PowerShell in the download folder, then paste:

       ```powershell
       Get-Content -Raw .\AuthKey_YOURKEYID.p8 | Set-Clipboard
       ```
   - Under **Variables**, add:
     - `APPLE_TEAM_ID`: your Team ID.
     - `TESTFLIGHT_BUNDLE_ID`: only if you didn't use `dev.deepfocus.app`.
     - `TESTFLIGHT_VERSION`: optional; the default is `1.0`.
     - `TESTFLIGHT_ENABLED`: `true`.

   Secrets stay hidden, even though the repository is public. Pull request runs never use them and never upload. Then delete the `.p8` from Downloads, or keep it somewhere private.
7. **Upload the first build.** In **Actions → Deep for TestFlight → Run workflow**, choose `deep/iphone-personal`. After about 15 minutes the build appears in App Store Connect → your app → **TestFlight**. Apple processes it for a few more minutes.
8. **Answer the encryption question.** The first build shows **Missing Compliance**. Click **Manage** and answer Apple's export compliance questions. Deep's encrypted backup uses the encryption built into iOS. Answer for your situation; if unsure, Apple's help page next to the question explains each option.
9. **Fill in the test information.** Under TestFlight → **Test Information**:
   - **Beta App Description:** for example, "A calm focus timer and journal. Try a few focus sessions and tell me what felt good or confusing."
   - **Feedback Email.**
   - **Beta App Review** contact details. In the notes, say no sign-in is needed.
10. **Try it yourself first.** Add yourself to an **Internal Testing** group. Internal builds need no review, so you can install Deep from TestFlight on your iPhone right away.
11. **Open it to testers.** Create an **External Testing** group, for example "Testers", add the build and submit it for review. Apple reviews the first build you share outside your team. Once it's approved, turn on **Public Link**, optionally set a tester limit, and copy the link into [Testers.md](Testers.md).

## Every build after that

Each push to `deep/iphone-personal` uploads a new build, numbered after its workflow run. Add it to the External group; later builds usually don't need a full review. Testers get it in TestFlight, automatically if they turned on Automatic Updates, and their journal stays.

A TestFlight build stays installable for 90 days, so keep shipping at least that often.

## Moving from Deep Personal

TestFlight's Deep is a separate app from a sideloaded Deep Personal: a different app ID, so separate storage. Turn on Automatic backup in Deep Personal first. Then in TestFlight's Deep, tap **Used Deep before?** on Today and choose that folder.
