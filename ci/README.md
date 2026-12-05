# Continuous integration

`core-tests.yml` builds the shared C++ core and runs its tests on macOS and Linux for every push.

To switch it on, copy it to `.github/workflows/core-tests.yml`. It lives here because the access token
used to publish this repository could not create workflow files (GitHub only allows that with the
`workflow` scope). On GitHub you can do it in the browser: **Add file ▸ Create new file**, name it
`.github/workflows/core-tests.yml`, paste the contents and commit.
