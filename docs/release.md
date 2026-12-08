# Releasing to pub.dev

Four packages are published, in lockstep: one version for all of them.

| Package | Published | Note |
| --- | --- | --- |
| `open_transport` | yes | the strict codecs and the session layer; the other three depend on it |
| `open_transport_websocket` | yes | the WebSocket binding |
| `open_transport_web` | yes | the browser WebTransport binding (dart2wasm only) |
| `open_transport_generator` | yes | the typed client generator |
| `open_transport_native` | no | `publish_to: none`; native WebTransport is not done (issue 20) |

A package is published when its pubspec has no `publish_to: none`. No published package may depend on an
unpublished one (`Scripts/set_version.dart check` refuses it), so `open_transport_native` and its Rust build
hook never reach an archive.

## Where things stand

The Dart release line is `0.2.0`: betas `0.2.0-beta.N`, then `0.2.0`. The `VERSION` file holds it and every script
reads it from there. `open_transport` 0.1.0 is also on pub.dev (an early upload, 2026-12-08T14:25:44Z, with no
publisher; the owner retracts it, see the first publish). A version number is never reused, even after a
retraction, so `0.1.0` stays taken for `open_transport` and the release line starts above it. The other three
packages are not on pub.dev. NuGet versions are independent of these.

## Versions

The `VERSION` file holds the release, `X.Y.Z`. A beta of it is `X.Y.Z-beta.N`, the production release is
`X.Y.Z`. The source tree always holds the release; the version of a beta is set from the tag, in the runner's
clone only, by `Scripts/set_version.dart`. It sets `version:` in the four pubspecs and every dependency on one of
them (a development dependency too, `open_transport_native` too) to one form:

```yaml
open_transport: ">=X.Y.Z-beta.3 <X.Y.(Z+1)"
```

The form is the version through the end of its release train. It is not the exact version: `dart pub publish`
(Dart 3.14) warns about a dependency that allows one version, and a warning fails the command (`--ignore-warnings`
would also hide real ones). `package:decimal` is constrained the same way, `>=3.2.7 <3.3.0`, for the same reason
(issue 38 is about its slow path). The script refuses a tree whose published versions differ, whose constraints
are not in that form, whose `VERSION` does not match, whose changelog has no `## X.Y.Z` heading or does not name
the version (the registry's own check), or that has a dependency cycle or a published package that depends on an
unpublished one. It writes nothing unless the result is consistent. For a beta it adds a heading
`## X.Y.Z-beta.N` above the notes of the release in each changelog.

Because the constraint allows only the release train, a patch release of one package is a patch release of all
four. To move to another release, put a `## X.Y.Z` heading above the notes in the changelog of each published
package, then run `dart Scripts/set_version.dart bump X.Y.Z`: it rewrites `VERSION`, the four versions and the
constraints, or refuses and writes nothing.

```text
dart test Scripts/test                          # its tests
dart Scripts/set_version.dart check [version]   # refuse an inconsistent tree
dart Scripts/set_version.dart set <version>     # rewrite the tree for a beta or the release of VERSION
dart Scripts/set_version.dart bump <X.Y.Z>      # move the whole tree to another release
dart Scripts/set_version.dart order             # the published directories, dependencies first
```

## What the archive carries

`lib`, `bin` (the generator), the README, the CHANGELOG, the LICENSE and the pubspec. Each package has a
`.pubignore` that leaves out `test`, `tool`, `benchmark`, `dart_test.yaml` and, for the generator, `docs` (a
design note that is out of date, issue 25). The tests read the spec checkout beside the repository and, for the
WebSocket package, a host built from the OpenTransport.NET repository, so they cannot run from an archive. This
also keeps the recorded frame in `open_transport_websocket/test/captures` (bytes produced by the writer of a
previous format, with its provenance) and the C# loopback host out of what is published. `THIRD-PARTY-NOTICES.md`
lists third-party text in the repository; none of it is in an archive.

## How a release is cut

`release.yml` runs on a push to `beta` or `production`, or by hand.

1. `plan` computes the version. On `beta`: `X.Y.Z-beta.N`, N one more than the highest `vX.Y.Z-beta.*` tag. On
   `production`: `X.Y.Z`, and only when the commit already carries a `vX.Y.Z-beta.N` tag (beta is always
   promoted). It refuses a version whose tag exists, and a beta of a release whose tag `vX.Y.Z` exists. Two pushes
   in quick succession leave one pending run (the second is replaced by a third): push again if a commit was
   skipped.
2. `verify` refuses a release number that pub.dev already has as a stable version for any of the four packages
   (a beta of it would sort below it), then sets that version (`Scripts/package_release.sh`, which commits it in the runner's clone and never
   pushes), runs `dart pub publish --dry-run` on each package, then format, analyze and the tests of the four
   packages as `ci.yml` runs them.
3. `tag` (only when publishing) creates the tag `vX.Y.Z[-beta.N]` on the verified commit and starts `publish.yml`
   on that tag. A tag made with the workflow token starts no workflow by itself, so the start is explicit.
4. `publish.yml`, on the tag:
   - `package` (no token): checks the ref is a tag of the form `vX.Y.Z[-beta.N]` on the `beta` branch (a beta) or
     the `production` branch (a release), sets the version, dry-runs the packages, builds one archive per
     package with no network and uploads them.
   - `publish`: waits for the approval of the environment `pub-publish`, then uploads the archives with
     `dart pub publish --from-archive`, dependencies first. It checks out nothing and runs no code of this
     repository; a version that pub.dev already has is skipped, so a failed run can be started again.
   - `release`: creates the GitHub release of the tag (a prerelease for a beta).

pub.dev accepts a publish only from a run on a tag that matches the tag pattern of the package, with the
version of the tag equal to the version in the archive. All four packages use the pattern `v{{version}}`, so one
tag and one approval publish the four.

`dart pub publish --to-archive` and `--from-archive` work on Dart 3.14 but are not listed in its `--help`; the
workflows pin the SDK to 3.14.0 and the pin moves only after a run of `release.yml` in dry-run mode on the new SDK.

### Dry run

Run `release.yml` by hand from the Actions tab (workflow dispatch, mode `dry-run`, the default) on any branch:
it plans and verifies and creates no tag, no release and no publish. `publish.yml` has no dry-run mode: its
`package` job is the dry run, and the job `publish` is the one that publishes.

On a machine, in a scratch clone (the script commits locally and pushes nothing; no login is needed):

```text
git clone https://github.com/Objective-Holdings-Inc/OpenTransport.Dart.git scratch
cd scratch
git config user.email noreply@objective.holdings
Scripts/package_release.sh 0.2.0-beta.1
```

It prints `Package has 0 warnings.` once per package and exits 0. A warning fails it.

## Settings only the owner can make

On GitHub, once the repository is public:

- Environment `pub-publish`
  (<https://github.com/Objective-Holdings-Inc/OpenTransport.Dart/settings/environments>): required reviewers are
  the owner only; turn off "Allow administrators to bypass configured protection rules" (otherwise any
  administrator publishes with no review); Deployment branches and tags: "Selected branches and tags" with one
  rule, ref type Tag, pattern `v*`. Leave "Prevent self-review" off while the owner is the only reviewer (it
  could leave a run nobody may approve); turn it on with a second reviewer.
- A tag ruleset on `v*` (<https://github.com/Objective-Holdings-Inc/OpenTransport.Dart/settings/rules>) with
  "Restrict updates", "Restrict deletions" and "Block force pushes": a published tag never moves. Do not turn on
  "Restrict creations": the job `tag` creates tags with the workflow token, and GitHub's documentation of ruleset
  bypass actors (roles, teams, GitHub Apps, Dependabot) does not say that the workflow token can bypass, so the
  cut would be refused (untested; read the current rules page before trying). Creation is not what protects the
  registry: the approval of the environment is (next section). A person with write access can also skip
  `release.yml` and push a tag themselves, which ends in the same approval. If a creation restriction is wanted
  later, the `tag` job needs a credential that can bypass it, which is a stored secret; that is a decision to
  take then.
- Branch protection on `main`, `beta` and `production` (the same settings page, Rules): no force-push, no
  deletion, and a pull request required on `beta` and `production`, so that what is cut was reviewed.
- Actions on (<https://github.com/Objective-Holdings-Inc/OpenTransport.Dart/settings/actions>), with the default
  workflow token read-only.
- The spec repository `OpenTransport` public before the first run: the workflows clone it with no credential.

On pub.dev, for each of the four packages, in its Admin tab
(<https://pub.dev/packages/open_transport/admin>, <https://pub.dev/packages/open_transport_generator/admin>,
<https://pub.dev/packages/open_transport_web/admin>, <https://pub.dev/packages/open_transport_websocket/admin>;
names as in the registry's documentation and server code, read on 2026-12-08; where a screen differs, stop and
read the screen):

- Publisher: `objective.holdings` (<https://pub.dev/publishers/objective.holdings>; created at
  <https://pub.dev/create-publisher> with a domain proof). Moving a package to it is a transfer, irreversible.
- Automated publishing, enable publishing from GitHub Actions: repository
  `Objective-Holdings-Inc/OpenTransport.Dart`; tag pattern `v{{version}}` (the same for all four); enable only the
  `workflow_dispatch` event and leave `push` off (nothing publishes on a push; enabling it only lets more runs
  obtain a token); require a GitHub Actions environment: `pub-publish`.

## The approver checklist

The approval click on `pub-publish` is the only gate between a run and the registry. The workflow's own checks
(the tag form, the branch ancestry) live in a file that a person with write access can change on a branch, tag
and start, so they guard against mistakes, not against that person. Before approving, check all of these:

1. The run is of `.github/workflows/publish.yml`, and you know where it came from: a `release.yml` run you or a
   push of yours started, or a retry you started. If you did not start it and do not recognize it, reject it.
2. The tag is `v0.2.0-beta.N` or `v0.2.0` of a cut you expect, and its commit is the commit of that
   `release.yml` run.
3. The tagged commit is reviewed code: `git merge-base --is-ancestor <tag> origin/main` succeeds (it is a commit
   that was merged to `main`), and `git diff origin/main..<tag> -- .github Scripts` shows nothing you do not
   expect. A commit pushed straight to `beta` that changes only a library file passes the second check alone.
4. The job `package` passed, and its log lists the four directories in order and `Package has 0 warnings.` four
   times.

Anything else: reject, and look at who can push tags, branches and workflows.

## The first publish is by hand

The owner publishes the first version of each new package by hand from a machine of their own; no agent logs in
to pub.dev. pub.dev can switch on automated publishing only for a package that exists, and the `pub` command
cannot publish a new package to a verified publisher: a new package is uploaded under the Google account of whoever
is logged in, then transferred. `open_transport` is already on pub.dev, so it is only retracted at 0.1.0 and
transferred.

Do these in order. Do not push to `beta` or `production` before step 6: a push there cuts a release, tags the
version and asks for an approval that the registry would refuse for a package that does not exist yet (and the tag
would then exist at the wrong commit). `main` already holds `VERSION` 0.2.0.

1. Retract `open_transport` 0.1.0 (within seven days of 2026-12-08): <https://pub.dev/packages/open_transport/admin>,
   the section for recent versions, Retract. The number stays taken; `0.2.0` is the release line.
2. Transfer `open_transport` to the publisher on the same page: Publisher, type `objective.holdings`, Transfer to
   Publisher. The publisher is at <https://pub.dev/publishers/objective.holdings>.
3. On GitHub, switch on Actions and make the settings above (the environment and the rules need the public
   repository), then run `release.yml` in dry-run mode on `main`
   (<https://github.com/Objective-Holdings-Inc/OpenTransport.Dart/actions/workflows/release.yml>, Run workflow,
   mode `dry-run`) and read its result.
4. From a clean clone of `main`, on your machine, publish all four at `0.2.0-beta.1`, in this order
   (`open_transport` first: the registry needs the package a dependency names). Write the commit it prints
   next to `sha=` down; you need it again in step 6.

   ```text
   git clone https://github.com/Objective-Holdings-Inc/OpenTransport.Dart.git first-publish
   cd first-publish
   git config user.email noreply@objective.holdings
   sha="$(git rev-parse HEAD)"; echo "sha=$sha"
   Scripts/package_release.sh 0.2.0-beta.1
   (cd packages/open_transport && dart pub publish)
   (cd packages/open_transport_generator && dart pub publish)
   (cd packages/open_transport_web && dart pub publish)
   (cd packages/open_transport_websocket && dart pub publish)
   dart pub logout
   ```

   The script prints `Package has 0 warnings.` four times (a hint that an earlier version of `open_transport` is
   newer is not a warning). Each `dart pub publish` prints the file list and asks to confirm; answer `y` only when
   the list holds `lib`, the README, the CHANGELOG, the LICENSE and the pubspec (and `bin` for the generator) and
   no `test`. The first run opens a browser to sign in to Google; that account must be an uploader of
   `open_transport` and an admin of the publisher. Run `dart pub logout` after the four uploads, and also if one
   of them failed and you stop: it removes the stored login, so no later process on the machine can upload with
   it.
5. Transfer the three new packages to `objective.holdings` in their Admin tabs
   (<https://pub.dev/packages/open_transport_generator/admin>, <https://pub.dev/packages/open_transport_web/admin>,
   <https://pub.dev/packages/open_transport_websocket/admin>), then set the Admin settings above on all four.
6. Cut: `git push origin "${sha:?}:refs/heads/beta"`, with `sha` the commit of step 4 (set it again if this is a
   new terminal: an empty `sha` would make the refspec a deletion of `beta`; the `:?` refuses it). The cut tags
   `v0.2.0-beta.1` at it, starts `publish.yml`, and after your approval finds all four versions on pub.dev, skips
   them and creates the GitHub release. That run proves the approval and the skip, not the token: setup-dart mints
   it, but nothing is uploaded, so the first upload through it is `-beta.2`. If `beta` already exists at another
   commit, tag by hand instead:
   `git tag v0.2.0-beta.1 "$sha" && git push origin v0.2.0-beta.1`, then
   `gh release create v0.2.0-beta.1 --verify-tag --prerelease --generate-notes`.

From then on a push to `beta` (a merged pull request) cuts the next beta (`-beta.2`) and publishes it after the
approval click.

## Rollback

A published version is never deleted. Retract it: pub.dev, the package, the Admin tab, Retract (within seven days
of publication; it can be restored within seven days of retraction). A retracted version stays resolvable for
those who locked it and no new resolution picks it. Its number stays taken. Then fix forward: the next beta or
release. The tag and the GitHub release of a retracted version stay as the record; edit the release notes to say
it is retracted. If `publish.yml` fails after some packages were published, start it again on the same tag
(`gh workflow run publish.yml --ref v0.2.0-beta.2`): the packages already on pub.dev are skipped. If a
package cannot be published at that version, retract the ones that were, and cut the next version.

## What only the owner can do

- Create the pub.dev publisher `objective.holdings` (domain proof), and be an uploader and admin of it.
- The first upload of each new package, the transfers, the pub.dev settings above, every retraction, and
  `dart pub logout` after a manual upload.
- The GitHub settings above, and each approval click.
- Every login to a registry. No agent host holds a registry credential, and nothing in the workflows needs one.

## Not tested until the repository is public

GitHub Actions are off, so no workflow has run. `actionlint` (with `shellcheck`) lints the files; the plan logic,
the version script, the dry run of the four packages and the archives (built with no network by
`unshare -rn`) were run on a machine. Unproven until the first run: the cloned spec checkout in the runner, the
`sudo unshare -n` archive step on a runner, the OIDC token, the registry's acceptance of a publish from
`workflow_dispatch` on a tag with the environment (read from the registry's server code, not tried), the `curl`
check of an existing version and the registry check of `verify`, `gh workflow run` on a tag, the first upload
through the token (`-beta.2`), and whether the workflow token can create a tag under
a tag ruleset that restricts creation.
