/**
 * Is a game regular season, judged from its nflverse id alone (YYYY_WW_AWAY_HOME)?
 * null when the id does not say. The same rule as regular_season_by_id() in
 * R/regular_season.R: regular-season weeks are 1..17 for 1999-2020 and 1..18 from 2021,
 * and the postseason follows. tests/fixtures/regular_season_ids.json holds both to it.
 */
const GAME_ID = /^([0-9]{4})_([0-9]{2})_[A-Z]{2,3}_[A-Z]{2,3}$/;

export function regularSeasonById(gameId: string | null | undefined): boolean | null {
  const match = typeof gameId === 'string' ? GAME_ID.exec(gameId) : null;
  if (!match) return null;
  const season = Number(match[1]);
  const week = Number(match[2]);
  if (season < 1999 || week < 1) return null;
  return week <= (season >= 2021 ? 18 : 17);
}
