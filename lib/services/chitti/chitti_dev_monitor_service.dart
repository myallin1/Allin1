// ================================================================
// chitti_dev_monitor_service.dart — read-only GitHub status feed for
// the admin app's Development Monitor screen.
// ================================================================
// NEW (Sep 1 2026 — Nizam: "laptop ilamaye claude codes and bugs edit
// panni atha gemini audit panni... apk generate panni githubla upload
// panni namaku antha link... athuku thani monitoring ui namma admin
// app la irukanum nan multitasking pandren so nan kulappamillama
// understand").
//
// The pipeline this watches ALREADY EXISTS end to end — nothing here
// creates or triggers it:
//   - ChittiDevTaskService opens a "@claude" issue (Chitti, by voice)
//   - .github/workflows/ci-cd.yml builds the APK and publishes a
//     GitHub Release with the .apk attached
//   - .github/workflows/gemini_cto_review.yml runs the Gemini audit
// What was missing is a way for ONE person running all of this from a
// phone to SEE where a change currently is without opening GitHub and
// reading three different pages. That is all this service does: three
// read-only GitHub API calls, no writes, no triggering.
//
// Deliberately reuses ChittiDevTaskService's existing secure token and
// repo settings rather than adding a second copy of either — the token
// is already scoped by the admin on github.com, and a second storage
// key would just be another thing that can drift out of sync.
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'chitti_dev_task_service.dart';

/// One CI run (a GitHub Actions workflow run).
@immutable
class DevWorkflowRun {
  const DevWorkflowRun({
    required this.name,
    required this.status,
    required this.conclusion,
    required this.branch,
    required this.url,
    required this.updatedAt,
  });

  final String name;

  /// queued | in_progress | completed
  final String status;

  /// success | failure | cancelled | null (still running)
  final String? conclusion;
  final String branch;
  final String url;
  final DateTime? updatedAt;

  bool get isRunning => status != 'completed';
  bool get isSuccess => conclusion == 'success';
  bool get isFailure => conclusion == 'failure' || conclusion == 'timed_out';
}

/// One dev task Chitti (or Nizam) opened as a GitHub issue.
@immutable
class DevTaskIssue {
  const DevTaskIssue({
    required this.number,
    required this.title,
    required this.state,
    required this.url,
    required this.updatedAt,
    this.codexStage,
    this.pullRequestUrl,
  });

  final int number;
  final String title;

  /// open | closed
  final String state;
  final String url;
  final DateTime? updatedAt;

  /// Null for existing Claude/Gemini issues.
  final String? codexStage;
  final String? pullRequestUrl;
}

/// One pull request against this repo — the "did Claude Code actually
/// finish, and is it safe to merge" answer to a dev task issue.
///
/// NEW (Sep 6 2026 — Nizam: "chitti PR verify pandrathum app kulla
/// pannalam"). fetch() above deliberately filters PRs OUT of its
/// issues list (GitHub's issues endpoint returns them mixed in,
/// tagged with a `pull_request` key) because that list is for dev
/// TASKS; this is the PR itself, fetched separately via the richer
/// `/pulls` endpoint, which is what actually carries draft/merged/
/// mergeable state — the issues endpoint doesn't.
@immutable
class DevPullRequest {
  const DevPullRequest({
    required this.number,
    required this.title,
    required this.state,
    required this.isDraft,
    required this.merged,
    required this.mergeableState,
    required this.url,
    required this.updatedAt,
  });

  final int number;
  final String title;

  /// open | closed (GitHub calls a merged PR "closed" too — see [merged]
  /// for the actual distinction that matters to "is it done").
  final String state;
  final bool isDraft;
  final bool merged;

  /// GitHub's own classification: 'clean' (mergeable), 'dirty'
  /// (conflicts), 'blocked' (failing required checks/reviews),
  /// 'unstable' (non-required checks failing), 'unknown' (still
  /// computing — ask again shortly). Null if GitHub hasn't computed it
  /// yet for this response.
  final String? mergeableState;
  final String url;
  final DateTime? updatedAt;

  bool get isOpen => state == 'open';
}

/// One installable APK sitting on the rolling admin-test release.
///
/// NEW (Sep 4 2026 — Nizam: "suppose lastversion problem iruntha admin
/// previous versionuku poi switch panni pathukuramari set
/// pannnamuidyuma?"). The publish job tags every build
/// `latest-admin-test` and uploads `allin1-admin-<shortsha>.apk`, so
/// the release ACCUMULATES one asset per build rather than replacing
/// it — every previous version is already sitting there, and this type
/// is what finally exposes them to the admin instead of throwing all
/// but one away.
@immutable
class DevApkAsset {
  const DevApkAsset({
    required this.name,
    required this.downloadUrl,
    required this.sizeBytes,
    required this.updatedAt,
  });

  final String name;
  final String downloadUrl;
  final int sizeBytes;
  final DateTime? updatedAt;

  /// A human-readable label for this build.
  ///
  /// Handles both naming schemes the publish job has used:
  ///   allin1-admin-448ec5e3.apk                          -> `448ec5e3`
  ///   allin1-admin-b0044-v1.0.9+279-20260904-3649788f.apk -> `Build 0044 · v1.0.9+279`
  ///
  /// The second form exists because a page of eight identical-looking
  /// hex names was genuinely unreadable — see the "Rename with version
  /// + build number" step in ci-cd.yml. Old assets keep working, so
  /// rolling back to a pre-rename build still shows something useful.
  String get shortSha {
    final versioned = RegExp(r'allin1-admin-b(\d+)-v([^-]+)-').firstMatch(name);
    if (versioned != null) {
      return 'Build ${versioned.group(1)} · v${versioned.group(2)}';
    }
    final legacy = RegExp(r'allin1-admin-([0-9a-f]+)\.apk').firstMatch(name);
    return legacy?.group(1) ?? '';
  }

  String get sizeLabel =>
      '${(sizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

/// The newest published build the admin can install.
@immutable
class DevRelease {
  const DevRelease({
    required this.tag,
    required this.name,
    required this.htmlUrl,
    required this.apkUrl,
    required this.publishedAt,
    this.apkAssets = const [],
  });

  final String tag;
  final String name;
  final String htmlUrl;

  /// Direct .apk asset link for the NEWEST build on this release.
  ///
  /// FIX (Sep 4 2026 — Nizam: "new app build aiduchu but ... download
  /// link varala"). This used to be whichever .apk the GitHub API
  /// happened to list first, and since the release accumulates one
  /// asset per build, that was a MONTHS-old file, not the build just
  /// made. The admin downloaded, installed, and saw none of the new
  /// work — which read as "the build didn't happen". Now explicitly
  /// the most recently uploaded asset.
  final String? apkUrl;
  final DateTime? publishedAt;

  /// Every APK on this release, newest first — see [DevApkAsset].
  final List<DevApkAsset> apkAssets;
}

@immutable
class DevMonitorSnapshot {
  const DevMonitorSnapshot({
    required this.runs,
    required this.issues,
    required this.latestRelease,
    this.error,
  });

  final List<DevWorkflowRun> runs;
  final List<DevTaskIssue> issues;
  final DevRelease? latestRelease;
  final String? error;

  bool get hasError => error != null;
}

class ChittiDevMonitorService {
  ChittiDevMonitorService._();

  static const String _apiBase = 'https://api.github.com';

  /// Fetches CI runs, open dev-task issues, and the latest release in
  /// one pass. Returns a snapshot carrying [DevMonitorSnapshot.error]
  /// rather than throwing — this feeds a status screen, and a screen
  /// that shows "why it couldn't load" is far more useful to someone
  /// debugging from a phone than one that just renders empty.
  static Future<DevMonitorSnapshot> fetch({int limit = 10}) async {
    const empty = DevMonitorSnapshot(runs: [], issues: [], latestRelease: null);

    final token = await ChittiDevTaskService.readToken();
    // Public repositories can be monitored without credentials. Creating
    // issues and approving plans still require the owner's GitHub token.
    final hasToken = token != null && token.trim().isNotEmpty;

    final repo = await ChittiDevTaskService.readRepo();
    if (repo.owner.trim().isEmpty || repo.name.trim().isEmpty) {
      return const DevMonitorSnapshot(
        runs: [],
        issues: [],
        latestRelease: null,
        error: 'GitHub owner/repo not set — open Dev > Development Monitor '
            '> Repo Configuration.',
      );
    }

    final headers = {
      if (hasToken) 'Authorization': 'Bearer $token',
      'Accept': 'application/vnd.github+json',
      'X-GitHub-Api-Version': '2022-11-28',
    };
    final base = '$_apiBase/repos/${repo.owner}/${repo.name}';

    try {
      final results = await Future.wait([
        http.get(
          Uri.parse('$base/actions/runs?per_page=$limit'),
          headers: headers,
        ),
        http.get(
          Uri.parse(
            '$base/issues?state=all&sort=updated&direction=desc&per_page=${limit < 30 ? 30 : limit}',
          ),
          headers: headers,
        ),
        http.get(Uri.parse('$base/releases/latest'), headers: headers),
      ]);

      final runsRes = results[0];
      final issuesRes = results[1];
      final releaseRes = results[2];

      if (runsRes.statusCode == 401 || runsRes.statusCode == 403) {
        return DevMonitorSnapshot(
          runs: const [],
          issues: const [],
          latestRelease: null,
          error: hasToken
              ? 'GitHub rejected the token (${runsRes.statusCode}). It may be '
                  'expired, or missing the Actions/Contents read permission.'
              : 'GitHub public read limit reached (${runsRes.statusCode}). '
                  'Add a GitHub token in Dev > Development Monitor > '
                  'Repo Configuration to continue.',
        );
      }
      if (runsRes.statusCode == 404) {
        return DevMonitorSnapshot(
          runs: const [],
          issues: const [],
          latestRelease: null,
          error: 'Repo ${repo.owner}/${repo.name} not found or private. '
              'Check the repo, or add its GitHub token in Dev > '
              'Development Monitor > Repo Configuration.',
        );
      }

      final runs = <DevWorkflowRun>[];
      if (runsRes.statusCode == 200) {
        final body = jsonDecode(runsRes.body) as Map<String, dynamic>;
        for (final r in (body['workflow_runs'] as List<dynamic>? ?? [])) {
          final m = r as Map<String, dynamic>;
          runs.add(
            DevWorkflowRun(
              name: (m['name'] as String?) ?? 'Workflow',
              status: (m['status'] as String?) ?? 'unknown',
              conclusion: m['conclusion'] as String?,
              branch: (m['head_branch'] as String?) ?? '',
              url: (m['html_url'] as String?) ?? '',
              updatedAt: DateTime.tryParse((m['updated_at'] as String?) ?? ''),
            ),
          );
        }
      }

      final issues = <DevTaskIssue>[];
      if (issuesRes.statusCode == 200) {
        var codexCount = 0;
        for (final i in (jsonDecode(issuesRes.body) as List<dynamic>)) {
          final m = i as Map<String, dynamic>;
          // GitHub's issues endpoint returns pull requests too; they
          // carry a "pull_request" key. Filtering them keeps this list
          // to actual dev tasks, which is what this screen is for.
          if (m.containsKey('pull_request')) continue;
          final body = (m['body'] as String?) ?? '';
          final isCodex = body.split(RegExp(r'\r?\n')).any(
                (line) => line.trim() == '[chitti-codex]',
              );
          if (isCodex && codexCount >= 5) continue;
          if (isCodex) codexCount++;
          final labels = ((m['labels'] as List<dynamic>?) ?? [])
              .whereType<Map<String, dynamic>>()
              .map((label) => label['name'])
              .whereType<String>()
              .toSet();
          String? codexStage;
          if (isCodex) {
            if (labels.contains('chitti:failed')) {
              codexStage = 'Failed';
            } else if (labels.contains('chitti:review-ready')) {
              codexStage = 'PR ready';
            } else if (labels.contains('chitti:coding')) {
              codexStage = 'Approved · coding';
            } else if (labels.contains('chitti:awaiting-approval')) {
              codexStage = 'Plan ready · needs approval';
            } else if (labels.contains('chitti:planning')) {
              codexStage = 'Planning';
            } else {
              codexStage = 'Queued';
            }
          }
          String? pullRequestUrl;
          // Only a completed Codex issue needs an extra request. The worker
          // posts the draft PR URL in a marked issue comment.
          if (codexStage == 'PR ready') {
            final commentsRes = await http.get(
              Uri.parse('$base/issues/${m['number']}/comments?per_page=30'),
              headers: headers,
            );
            if (commentsRes.statusCode == 200) {
              final comments = jsonDecode(commentsRes.body) as List<dynamic>;
              for (final comment in comments.reversed) {
                final text =
                    (comment as Map<String, dynamic>)['body'] as String? ?? '';
                if (!text.startsWith('[chitti-codex-pr]')) continue;
                final match = RegExp(
                  r'https://github\.com/[^/\s]+/[^/\s]+/pull/\d+',
                ).firstMatch(text);
                if (match != null) {
                  pullRequestUrl = match.group(0);
                  break;
                }
              }
            }
          }
          issues.add(
            DevTaskIssue(
              number: (m['number'] as num?)?.toInt() ?? 0,
              title: (m['title'] as String?) ?? '(untitled)',
              state: (m['state'] as String?) ?? 'open',
              url: (m['html_url'] as String?) ?? '',
              updatedAt: DateTime.tryParse((m['updated_at'] as String?) ?? ''),
              codexStage: codexStage,
              pullRequestUrl: pullRequestUrl,
            ),
          );
        }
      }

      DevRelease? latest;
      // 404 here just means "no release published yet" — a normal state,
      // not an error worth surfacing.
      if (releaseRes.statusCode == 200) {
        final m = jsonDecode(releaseRes.body) as Map<String, dynamic>;
        // See DevRelease.apkUrl: collect ALL apks and sort newest
        // first, rather than taking whichever one the API listed first.
        // AUDIT FIX (Sep 10 2026 — Nizam: "admin app kullaye 4 appum
        // updated version display agumanu paathuko"). This used to
        // collect EVERY .apk on the release regardless of flavor —
        // ci-cd.yml's rolling release carries all 4
        // (allin1-admin/customer/hero/seller-*.apk) uploaded in the
        // same run, so `apks.first` after sorting by upload time was
        // effectively a coin flip between them. An admin tapping
        // "Download APK & Test" could silently get the CUSTOMER app
        // instead of their own, and DevApkAsset.shortSha's regex only
        // ever matches an `allin1-admin-` filename, so a non-admin
        // asset that DID win the sort rendered its version label
        // blank. This screen is documented (see the file header) as
        // admin's OWN build history — scoped to admin-flavor assets
        // only, matching that intent.
        final apks = <DevApkAsset>[];
        for (final a in (m['assets'] as List<dynamic>? ?? [])) {
          final asset = a as Map<String, dynamic>;
          final name = (asset['name'] as String?) ?? '';
          final url = asset['browser_download_url'] as String?;
          if (url == null || !name.toLowerCase().endsWith('.apk')) continue;
          if (!name.startsWith('allin1-admin-')) continue;
          apks.add(
            DevApkAsset(
              name: name,
              downloadUrl: url,
              sizeBytes: (asset['size'] as num?)?.toInt() ?? 0,
              updatedAt:
                  DateTime.tryParse((asset['updated_at'] as String?) ?? ''),
            ),
          );
        }
        apks.sort((a, b) {
          final at = a.updatedAt;
          final bt = b.updatedAt;
          if (at == null && bt == null) return 0;
          if (at == null) return 1;
          if (bt == null) return -1;
          return bt.compareTo(at);
        });
        latest = DevRelease(
          tag: (m['tag_name'] as String?) ?? '',
          name:
              (m['name'] as String?) ?? (m['tag_name'] as String?) ?? 'Release',
          htmlUrl: (m['html_url'] as String?) ?? '',
          apkUrl: apks.isEmpty ? null : apks.first.downloadUrl,
          publishedAt: DateTime.tryParse((m['published_at'] as String?) ?? ''),
          apkAssets: apks,
        );
      }

      return DevMonitorSnapshot(
        runs: runs,
        issues: issues,
        latestRelease: latest,
      );
    } catch (e) {
      return DevMonitorSnapshot(
        runs: empty.runs,
        issues: empty.issues,
        latestRelease: null,
        error: 'Could not reach GitHub: $e',
      );
    }
  }

  /// Fetches recent pull requests — the "verify" half of "create the
  /// task and verify the PR", both from inside the app. A single
  /// [prNumber] fetches exactly that PR (used when Chitti's caller
  /// already knows which one); omitting it lists the most recent
  /// [limit] PRs, newest first, open or closed.
  ///
  /// Same never-throw, explain-why contract as fetch() above — this
  /// feeds a voice/chat answer, and "could not reach GitHub: <reason>"
  /// spoken aloud is far more useful than a silent empty list.
  static Future<({List<DevPullRequest> pullRequests, String? error})>
      fetchPullRequests({int? prNumber, int limit = 5}) async {
    final token = await ChittiDevTaskService.readToken();
    final hasToken = token != null && token.trim().isNotEmpty;

    final repo = await ChittiDevTaskService.readRepo();
    if (repo.owner.trim().isEmpty || repo.name.trim().isEmpty) {
      return (
        pullRequests: <DevPullRequest>[],
        error: 'GitHub owner/repo not set — open Dev > Development Monitor '
            '> Repo Configuration.',
      );
    }

    final headers = {
      if (hasToken) 'Authorization': 'Bearer $token',
      'Accept': 'application/vnd.github+json',
      'X-GitHub-Api-Version': '2022-11-28',
    };
    final base = '$_apiBase/repos/${repo.owner}/${repo.name}';

    DevPullRequest parsePr(Map<String, dynamic> m) => DevPullRequest(
          number: (m['number'] as num?)?.toInt() ?? 0,
          title: (m['title'] as String?) ?? '(untitled)',
          state: (m['state'] as String?) ?? 'open',
          isDraft: m['draft'] == true,
          merged: m['merged'] == true ||
              ((m['merged_at'] as String?)?.isNotEmpty ?? false),
          mergeableState: m['mergeable_state'] as String?,
          url: (m['html_url'] as String?) ?? '',
          updatedAt: DateTime.tryParse((m['updated_at'] as String?) ?? ''),
        );

    try {
      if (prNumber != null) {
        final res = await http.get(
          Uri.parse('$base/pulls/$prNumber'),
          headers: headers,
        );
        if (res.statusCode == 404) {
          return (
            pullRequests: <DevPullRequest>[],
            error:
                'No pull request #$prNumber found on ${repo.owner}/${repo.name}.',
          );
        }
        if (res.statusCode == 401 || res.statusCode == 403) {
          return (
            pullRequests: <DevPullRequest>[],
            error: hasToken
                ? 'GitHub rejected the token (${res.statusCode}).'
                : 'GitHub public read limit reached (${res.statusCode}).',
          );
        }
        if (res.statusCode != 200) {
          return (
            pullRequests: <DevPullRequest>[],
            error: 'GitHub returned ${res.statusCode} for PR #$prNumber.',
          );
        }
        return (
          pullRequests: [parsePr(jsonDecode(res.body) as Map<String, dynamic>)],
          error: null,
        );
      }

      final res = await http.get(
        Uri.parse(
          '$base/pulls?state=all&sort=updated&direction=desc&per_page=$limit',
        ),
        headers: headers,
      );
      if (res.statusCode == 401 || res.statusCode == 403) {
        return (
          pullRequests: <DevPullRequest>[],
          error: hasToken
              ? 'GitHub rejected the token (${res.statusCode}).'
              : 'GitHub public read limit reached (${res.statusCode}).',
        );
      }
      if (res.statusCode != 200) {
        return (
          pullRequests: <DevPullRequest>[],
          error: 'GitHub returned ${res.statusCode} listing pull requests.',
        );
      }
      final list = (jsonDecode(res.body) as List<dynamic>)
          .map((e) => parsePr(e as Map<String, dynamic>))
          .toList();
      return (pullRequests: list, error: null);
    } catch (e) {
      return (
        pullRequests: <DevPullRequest>[],
        error: 'Could not reach GitHub: $e'
      );
    }
  }

  /// Fetches the current `latest-admin-test` release — the rolling
  /// build ci-cd.yml's `publish_admin_test_build` job publishes on
  /// every push to main. This is the build Nizam is meant to install
  /// and try before deciding whether it should reach customers.
  static Future<({DevTestBuild? build, String? error})>
      fetchLatestTestBuild() async {
    final token = await ChittiDevTaskService.readToken();
    final hasToken = token != null && token.trim().isNotEmpty;
    final repo = await ChittiDevTaskService.readRepo();
    if (repo.owner.trim().isEmpty || repo.name.trim().isEmpty) {
      return (
        build: null,
        error: 'GitHub owner/repo not set — open Dev > Development Monitor '
            '> Repo Configuration.'
      );
    }

    final headers = {
      if (hasToken) 'Authorization': 'Bearer $token',
      'Accept': 'application/vnd.github+json',
      'X-GitHub-Api-Version': '2022-11-28',
    };

    try {
      final res = await http.get(
        Uri.parse(
          '$_apiBase/repos/${repo.owner}/${repo.name}/releases/tags/latest-admin-test',
        ),
        headers: headers,
      );
      if (res.statusCode == 404) {
        return (
          build: null,
          error: 'No test build published yet — push to main first.'
        );
      }
      if (res.statusCode == 401 || res.statusCode == 403) {
        return (
          build: null,
          error: hasToken
              ? 'GitHub rejected the token (${res.statusCode}).'
              : 'GitHub public read limit reached (${res.statusCode}).'
        );
      }
      if (res.statusCode != 200) {
        return (
          build: null,
          error: 'GitHub returned ${res.statusCode} fetching the test build.'
        );
      }
      final m = jsonDecode(res.body) as Map<String, dynamic>;
      final assets =
          (m['assets'] as List<dynamic>? ?? []).cast<Map<String, dynamic>>();
      final apkUrls = <String, String>{};
      for (final a in assets) {
        final name = (a['name'] as String?) ?? '';
        final url = (a['browser_download_url'] as String?) ?? '';
        if (url.isEmpty) continue;
        if (name.startsWith('allin1-admin-')) apkUrls['admin'] = url;
        if (name.startsWith('allin1-customer-')) apkUrls['customer'] = url;
        if (name.startsWith('allin1-hero-')) apkUrls['hero'] = url;
        if (name.startsWith('allin1-seller-')) apkUrls['seller'] = url;
      }
      return (
        build: DevTestBuild(
          title: (m['name'] as String?) ?? 'latest-admin-test',
          publishedAt: DateTime.tryParse((m['published_at'] as String?) ?? ''),
          releaseUrl: (m['html_url'] as String?) ?? '',
          apkUrls: apkUrls,
        ),
        error: null,
      );
    } catch (e) {
      return (build: null, error: 'Could not reach GitHub: $e');
    }
  }

  /// Fires `promote-release.yml` (workflow_dispatch) — the ONLY path
  /// that pushes a build into myallin1/Allin1-update-release, which is
  /// the repo every live app actually checks for updates
  /// (lib/services/app_update_checker.dart). Nothing in the app calls
  /// this without the admin having tapped an explicit "Approve &
  /// Release" button first — this is a one-way door for every
  /// customer's phone, never something Chitti or a background process
  /// triggers on its own.
  static Future<({bool success, String? error})>
      promoteTestBuildToCustomers() async {
    final token = await ChittiDevTaskService.readToken();
    if (token == null || token.trim().isEmpty) {
      return (success: false, error: 'No GitHub token saved yet.');
    }
    final repo = await ChittiDevTaskService.readRepo();
    if (repo.owner.trim().isEmpty || repo.name.trim().isEmpty) {
      return (success: false, error: 'GitHub owner/repo not set.');
    }

    try {
      final res = await http.post(
        Uri.parse(
          '$_apiBase/repos/${repo.owner}/${repo.name}/actions/workflows/promote-release.yml/dispatches',
        ),
        headers: {
          'Authorization': 'Bearer $token',
          'Accept': 'application/vnd.github+json',
          'X-GitHub-Api-Version': '2022-11-28',
        },
        body: jsonEncode(<String, dynamic>{
          'ref': 'main',
          'inputs': <String, String>{'source_tag': 'latest-admin-test'},
        }),
      );
      if (res.statusCode == 204) {
        return (success: true, error: null);
      }
      return (
        success: false,
        error: 'GitHub returned ${res.statusCode}: ${res.body}',
      );
    } catch (e) {
      return (success: false, error: 'Could not reach GitHub: $e');
    }
  }
}

/// The current admin-test rolling release — what Nizam is meant to
/// install and verify before approving it for customer release.
class DevTestBuild {
  const DevTestBuild({
    required this.title,
    required this.publishedAt,
    required this.releaseUrl,
    required this.apkUrls,
  });

  final String title;
  final DateTime? publishedAt;
  final String releaseUrl;

  /// Keyed by flavor: 'admin' | 'customer' | 'hero' | 'seller'.
  final Map<String, String> apkUrls;
}
