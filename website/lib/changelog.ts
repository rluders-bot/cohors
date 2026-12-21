import { githubReleases, type GitHubChangelogEntry } from '@fumadocs/changelog/github';

export const changelogRepository = { owner: 'rluders', repo: 'cohors' } as const;

/** The rolling development build (docs/release.md) is not a release: it stays off the changelog. */
export const developmentBuildTag = 'dev';

/**
 * Fetches the published releases for the changelog page at build time, without the rolling
 * development build, so the page still says no release exists until the first stable one.
 *
 * `GITHUB_TOKEN` authenticates the request when it is set: the Pages workflow passes its own
 * token, because unauthenticated requests share a per-IP rate limit with every other job on the
 * hosted runner's address. A failed request throws and fails the build. It is never turned into
 * an empty list, so the site never publishes "No releases have been published yet" when the
 * releases could not be read.
 */
export async function loadReleases(
  env: Record<string, string | undefined> = process.env,
): Promise<GitHubChangelogEntry[]> {
  const token = env.GITHUB_TOKEN || undefined;
  try {
    const { entries } = await githubReleases({ ...changelogRepository, token, perPage: 100 });
    return entries.filter((entry) => entry.id !== developmentBuildTag);
  } catch (error) {
    const hint = token
      ? ''
      : ' The request was not authenticated; set GITHUB_TOKEN (for example `GITHUB_TOKEN=$(gh auth token) npm run build`) to use the authenticated rate limit.';
    throw new Error(`Cannot build the changelog page: ${(error as Error).message}.${hint}`, {
      cause: error,
    });
  }
}
