/**
 * Rotation analysis (NBA_analytics#294): client-safe constants shared by the
 * /rotations routes, the sidebar and the standings table. No fs here, so the
 * Sidebar (a client component) can import it. File loaders live in
 * lib/rotationsData.ts.
 */

/**
 * Launch flag. While false, the "Rotations" sidebar entry and the link from the
 * /teams standings table are not rendered; /rotations, /rotations/<team> and
 * /rotations/methodology still build and work by direct URL. Flip to true when
 * the pilot launches. At that point also add 'Rotations' to NAV_GROUPS in
 * lib/navOrder.ts (byte-identical in all four sport repos) and to the
 * front-office landing accordion, then move the entry into Sidebar's NAV_ITEMS.
 */
export const ROTATIONS_NAV_ENABLED = false;

/**
 * Pilot team slugs used by generateStaticParams when
 * public/data/rotations/index.json has not been published yet. Mirrors
 * ROTATION_PILOT_TEAMS in config.R (NYK, LAL); file names and URLs use lower case.
 */
export const ROTATION_PILOT_TEAM_SLUGS_FALLBACK: readonly string[] = ['nyk', 'lal'];

/** Shown wherever a rotation file the page needs does not exist yet. */
export const ROTATION_DATA_MISSING_MESSAGE = 'Rotation data has not been published yet.';

/** Upper-case team code (as used inside files) to the lower-case URL/file slug. */
export const rotationTeamSlug = (team: string): string => team.toLowerCase();
