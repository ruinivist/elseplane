Uri gitHubAppInstallationUri(String slug) {
  if (!isGitHubAppSlug(slug)) {
    throw ArgumentError.value(slug, 'slug', 'Expected a valid GitHub App slug');
  }
  return Uri.https('github.com', '/apps/$slug/installations/new');
}

bool isGitHubAppSlug(String slug) => slug.length <= 100 && RegExp(r'^[a-z0-9](?:[a-z0-9-]*[a-z0-9])?$').hasMatch(slug);
