# Development workflow

The only active development branch is `test-flight`, based on `main`. Keep the single open PR targeting `main`; push incremental commits to that branch and update the same PR. Do not reset or rewrite main. Do not create another branch or PR unless the owner explicitly requests a restart.

The Xcode project is generated from `project.yml` by XcodeGen during GitHub Actions. Never commit generated `.xcodeproj` or `.xcworkspace` files.

Use the Test Run workflow for validation. Pull-request updates to the existing development PR trigger one validation run; pushes to `main` and manual dispatches also validate the repository. Use Build iOS IPA for unsigned device archive packaging. The IPA workflow can be triggered manually or by a commit message containing `[build-ipa]`.

Do not mark a task complete until the corresponding CI run succeeds. Do not claim an IPA exists until its artifact has been uploaded and verified.
