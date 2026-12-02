/**
 * Insight cards slot (NBA_analytics#301, W4): full (9 cards), partial (fewer
 * cards plus near-qualifying pairs), empty (unavailable_reason) and missing-file
 * states, the one-line note that only Impact stats get cards (NBA_analytics#317),
 * and the per-stat sentence wording in both directions. The test-only fixtures
 * are fed to the component directly; app code never reads them.
 */
import { describe, expect, it } from 'vitest';
import { render, screen, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import {
  ROTATION_CARDS_SCOPE_LINE,
  RotationCards,
  adjustedRawText,
  formatSigned,
  nearQualifyingCountText,
  rotationCardSentence,
} from '@/components/rotations/RotationCards';
import {
  ROTATION_DATA_MISSING_MESSAGE,
  ROTATION_STAT_META,
  parseRotationExplorerParams,
  rotationExplorerHref,
} from '@/lib/rotationsConfig';
import type { RotationCard, RotationCardsFile, RotationStatKey } from '@/lib/types';
import nykCards from '../fixtures/rotations/nyk_cards.json';
import lalEmpty from '../fixtures/rotations/lal_cards_empty.json';

const nyk = nykCards as RotationCardsFile;
const lal = lalEmpty as RotationCardsFile;

// Nine Impact cards, three per pair (every card is an Impact finding, #317).
const STATS: RotationStatKey[] = [
  'net_rating',
  'off_rating',
  'def_rating',
  'ts_pct',
  'tov_rate',
  'oreb_rate',
  'dreb_rate',
  'opp_efg_pct',
  'net_rating',
];

/** Nine cards built from the fixture's first card, three per pair, ranks 1..9. */
function fullFile(): RotationCardsFile {
  const base = nyk.cards[0];
  const pairs = [
    ['9000001', 'Test Guard One', '9000002', 'Test Guard Two'],
    ['9000003', 'Test Wing Three', '9000004', 'Test Forward Four'],
    ['9000005', 'Test Center Five', '9000006', 'Test Bench Six'],
  ];
  const cards: RotationCard[] = STATS.map((stat, i) => {
    const [aId, aName, bId, bName] = pairs[Math.floor(i / 3)];
    return {
      ...base,
      rank: i + 1,
      stat,
      player_a_id: aId,
      player_a_name: aName,
      player_b_id: bId,
      player_b_name: bName,
      adjusted: 2 + i,
      raw: 3 + i,
      interval_low: 0.5 + i,
      interval_high: 4 + i,
      minutes: 400 + i * 10,
      possessions: 800 + i * 20,
      explorer: { season: nyk.season, on: [aId, bId], off: [] },
    };
  });
  const alsoPassed: RotationCard = { ...nyk.also_passed[0], rank: 10 };
  return { ...nyk, cards, also_passed: [alsoPassed], near_qualifying: [], unavailable_reason: null };
}

describe('RotationCards: full state (9 cards)', () => {
  const file = fullFile();

  it('renders nine cards in rank order with every field', () => {
    render(<RotationCards team="NYK" cards={file} />);
    const items = screen.getAllByTestId('rotation-card');
    expect(items).toHaveLength(9);
    expect(items.map((el) => el.getAttribute('data-rank'))).toEqual(['1', '2', '3', '4', '5', '6', '7', '8', '9']);
    expect(screen.getByRole('list', { name: 'Insight cards' })).toBeInTheDocument();

    file.cards.forEach((card, i) => {
      const el = within(items[i]);
      expect(el.getByTestId('rotation-card-sentence')).toHaveTextContent(
        `With ${card.player_a_name} and ${card.player_b_name} on the floor together, `,
      );
      expect(el.getByTestId('rotation-card-figures')).toHaveTextContent(
        `adjusted ${formatSigned(card.adjusted)} (raw ${formatSigned(card.raw)})`,
      );
      expect(el.getByTestId('rotation-card-minutes')).toHaveTextContent(String(card.minutes));
      expect(el.getByTestId('rotation-card-possessions')).toHaveTextContent(String(card.possessions));
      expect(el.getByTestId('rotation-card-interval')).toHaveTextContent(
        `${formatSigned(card.interval_low)} to ${formatSigned(card.interval_high)}`,
      );
      expect(el.getByTestId('rotation-card-check')).toHaveTextContent(
        'Passed the multiple-test check (Benjamini-Hochberg, 10%).',
      );
      const link = el.getByRole('link', { name: /Open this split in the explorer/ });
      expect(link).toHaveAttribute('href', rotationExplorerHref('NYK', card.explorer));
      const parsed = parseRotationExplorerParams(link.getAttribute('href')!.split('?')[1].split('#')[0]);
      expect(parsed).toEqual({ season: '2026-27', on: card.explorer.on, off: [] });
    });
  });

  it('says in one plain line that only stats with a better direction get cards', () => {
    render(<RotationCards team="NYK" cards={file} />);
    expect(screen.getByTestId('rotation-cards-scope')).toHaveTextContent(
      'Cards cover stats where higher or lower is clearly better. Style stats (usage, shot mix, assist rate) are in the explorer.',
    );
    expect(ROTATION_CARDS_SCOPE_LINE).toBe(screen.getByTestId('rotation-cards-scope').textContent);
  });

  it('has no Impact or Style section headings and no category on the cards', () => {
    render(<RotationCards team="NYK" cards={file} />);
    expect(screen.queryByRole('heading', { name: 'Impact' })).toBeNull();
    expect(screen.queryByRole('heading', { name: 'Style' })).toBeNull();
    expect(screen.queryByRole('region', { name: 'Style' })).toBeNull();
    expect(screen.getAllByRole('heading', { level: 3 }).map((h) => h.textContent)).toEqual(['Also passed']);
    for (const el of screen.getAllByTestId('rotation-card')) {
      expect(el.hasAttribute('data-category')).toBe(false);
      expect(ROTATION_STAT_META[el.getAttribute('data-stat') as RotationStatKey].category).toBe('impact');
    }
  });

  it('uses the stat unit in the figures line', () => {
    render(<RotationCards team="NYK" cards={file} />);
    const items = screen.getAllByTestId('rotation-card');
    expect(within(items[0]).getByTestId('rotation-card-figures')).toHaveTextContent(
      'adjusted +2.0 (raw +3.0) points per 100 possessions',
    );
    expect(within(items[3]).getByTestId('rotation-card-figures')).toHaveTextContent(
      'adjusted +5.0 (raw +6.0) percentage points',
    );
  });

  it('lists also-passed entries as one linked line each and hides the bar explanation', () => {
    render(<RotationCards team="NYK" cards={file} />);
    expect(screen.getByRole('heading', { name: 'Also passed' })).toBeInTheDocument();
    const list = screen.getByTestId('rotation-also-passed');
    const links = within(list).getAllByRole('link');
    expect(links).toHaveLength(1);
    expect(links[0]).toHaveTextContent(
      'Test Guard One and Test Guard Two: offensive rating, adjusted +2.4 (raw +3.0) points per 100 possessions, 641 minutes',
    );
    expect(links[0]).toHaveAttribute('href', '/rotations/nyk?season=2026-27&on=9000001,9000002#explorer');
    expect(screen.queryByTestId('rotation-cards-bar')).toBeNull();
  });

  it('links the methodology page in a one-line summary', () => {
    render(<RotationCards team="NYK" cards={file} />);
    expect(screen.getByRole('link', { name: 'How these findings are checked' })).toHaveAttribute(
      'href',
      '/rotations/methodology',
    );
  });
});

describe('RotationCards: partial state', () => {
  it('shows the fixture cards, the also-passed line, the bar and near-qualifying pairs', () => {
    render(<RotationCards team="NYK" cards={nyk} />);
    expect(screen.getAllByTestId('rotation-card')).toHaveLength(4);
    expect(within(screen.getByTestId('rotation-also-passed')).getAllByRole('link')).toHaveLength(1);

    const bar = screen.getByTestId('rotation-cards-bar');
    expect(within(bar).getByRole('heading', { name: 'About the bar' })).toBeInTheDocument();
    expect(within(bar).getByTestId('rotation-bar-text')).toHaveTextContent(
      "A finding becomes a card only with at least 200 to 400 shared minutes (depending on the stat) for the pair, a bootstrap interval that excludes zero, and a pass on the multiple-test check (Benjamini-Hochberg) at 10% across all of NYK's pair and Impact-stat tests. Up to 9 cards are shown.",
    );
    expect(within(bar).queryByTestId('rotation-unavailable-reason')).toBeNull();
    const near = within(screen.getByTestId('rotation-near-qualifying')).getAllByRole('listitem');
    expect(near.map((li) => li.textContent)).toEqual([
      'Test Bench Six and Test Bench Seven, net rating: 251 shared minutes, within 49 minutes of qualifying',
      'Test Wing Three and Test Center Five, offensive rebound rate: 310 shared minutes, within 90 minutes of qualifying',
    ]);
  });

  it('quotes the floors of the Impact stats only in the bar', () => {
    // A Style floor under every Impact floor (as with shot mix at 100) is not a card floor.
    const file: RotationCardsFile = { ...nyk, floors: { ...nyk.floors, shot_mix: 100, usage: 150 } };
    render(<RotationCards team="NYK" cards={file} />);
    expect(screen.getByTestId('rotation-bar-text')).toHaveTextContent('at least 200 to 400 shared minutes');
  });
});

describe('RotationCards: empty state', () => {
  it('shows unavailable_reason, the bar and the near-qualifying pair, with no cards or also-passed list', () => {
    render(<RotationCards team="LAL" cards={lal} />);
    expect(screen.queryAllByTestId('rotation-card')).toHaveLength(0);
    expect(screen.queryByTestId('rotation-also-passed')).toBeNull();
    expect(screen.queryByRole('list', { name: 'Insight cards' })).toBeNull();
    expect(screen.getByTestId('rotation-cards-scope')).toHaveTextContent(ROTATION_CARDS_SCOPE_LINE);
    expect(screen.getByRole('heading', { name: 'No findings have passed the bar yet' })).toBeInTheDocument();
    expect(screen.getByTestId('rotation-unavailable-reason')).toHaveTextContent(lal.unavailable_reason!);
    expect(screen.getByTestId('rotation-bar-text')).toHaveTextContent('at least 300 shared minutes for the pair');
    expect(screen.getByTestId('rotation-near-qualifying')).toHaveTextContent(
      'Test Player Alpha and Test Player Beta, net rating: 212 shared minutes, within 88 minutes of qualifying',
    );
    expect(screen.getByRole('link', { name: 'How these findings are checked' })).toBeInTheDocument();
  });

  it('says so when no pair is close to qualifying, as plain text with no drawer', () => {
    render(<RotationCards team="LAL" cards={{ ...lal, near_qualifying: [] }} />);
    expect(screen.getByText('No pair is close to the minutes floor yet.')).toBeVisible();
    expect(screen.getByRole('heading', { name: 'Close to qualifying' })).toBeInTheDocument();
    expect(screen.queryByTestId('rotation-near-qualifying-drawer')).toBeNull();
    expect(screen.queryByTestId('rotation-near-qualifying')).toBeNull();
  });
});

describe('RotationCards: close-to-qualifying drawer', () => {
  it('is closed by default, while the cards, also-passed list and bar text stay visible', () => {
    render(<RotationCards team="NYK" cards={nyk} />);
    const drawer = screen.getByTestId('rotation-near-qualifying-drawer');
    expect(drawer.tagName).toBe('DETAILS');
    expect(drawer).not.toHaveAttribute('open');
    expect(screen.getByTestId('rotation-near-qualifying')).not.toBeVisible();
    expect(screen.getAllByTestId('rotation-card')[0]).toBeVisible();
    expect(screen.getByTestId('rotation-also-passed')).toBeVisible();
    expect(screen.getByTestId('rotation-bar-text')).toBeVisible();
  });

  it('shows the pairing count in its summary, singular for one', () => {
    render(<RotationCards team="NYK" cards={nyk} />);
    const summary = within(screen.getByTestId('rotation-near-qualifying-drawer')).getByText(/^Close to qualifying/);
    expect(summary).toHaveTextContent('Close to qualifying (2 pairings)');
    expect(nearQualifyingCountText(1)).toBe('1 pairing');
    expect(nearQualifyingCountText(47)).toBe('47 pairings');
  });

  it('reads "1 pairing" in the summary of a file with one near-qualifying pair', () => {
    render(<RotationCards team="LAL" cards={lal} />);
    expect(screen.getByTestId('rotation-near-qualifying-drawer')).toHaveTextContent('Close to qualifying (1 pairing)');
  });

  it('reveals the list when the summary is clicked', async () => {
    const user = userEvent.setup();
    render(<RotationCards team="NYK" cards={nyk} />);
    const drawer = screen.getByTestId('rotation-near-qualifying-drawer');
    await user.click(within(drawer).getByText('Close to qualifying (2 pairings)'));
    expect(drawer).toHaveAttribute('open');
    expect(screen.getByTestId('rotation-near-qualifying')).toBeVisible();
    expect(within(screen.getByTestId('rotation-near-qualifying')).getAllByRole('listitem')).toHaveLength(2);
  });
});

describe('RotationCards: missing file', () => {
  it('shows the not-published message and nothing else', () => {
    render(<RotationCards team="NYK" cards={null} />);
    expect(screen.getByTestId('rotation-cards-missing')).toHaveTextContent(ROTATION_DATA_MISSING_MESSAGE);
    expect(screen.queryByTestId('rotation-cards')).toBeNull();
    expect(screen.queryByRole('link')).toBeNull();
  });
});

describe('card sentence: per-stat wording', () => {
  const defCard = nyk.cards.find((c) => c.stat === 'def_rating')!;
  const lead = 'With Test Wing Three and Test Forward Four on the floor together,';
  const tail = " than when they aren't (adjusted).";
  const at = (stat: RotationStatKey, adjusted: number): string =>
    rotationCardSentence('NYK', { ...defCard, stat, adjusted });

  const cases: Array<[RotationStatKey, string, string]> = [
    ['net_rating', "NYK's scoring margin is 2.3 points per 100 possessions better", "NYK's scoring margin is 2.3 points per 100 possessions worse"],
    ['off_rating', 'NYK scores 2.3 more points per 100 possessions', 'NYK scores 2.3 fewer points per 100 possessions'],
    ['def_rating', 'NYK allows 2.3 more points per 100 possessions', 'NYK allows 2.3 fewer points per 100 possessions'],
    ['ast_rate', 'NYK assists on 2.3 percentage points more of its made field goals', 'NYK assists on 2.3 percentage points fewer of its made field goals'],
    ['ts_pct', "NYK's true shooting % is 2.3 percentage points higher", "NYK's true shooting % is 2.3 percentage points lower"],
    ['shot_mix', 'NYK takes 2.3 percentage points more of its shots at the rim or from three', 'NYK takes 2.3 percentage points fewer of its shots at the rim or from three'],
    ['tov_rate', 'NYK turns the ball over on 2.3 percentage points more of its plays', 'NYK turns the ball over on 2.3 percentage points fewer of its plays'],
    ['oreb_rate', 'NYK grabs 2.3 percentage points more of its own misses', 'NYK grabs 2.3 percentage points fewer of its own misses'],
    ['dreb_rate', "NYK grabs 2.3 percentage points more of its opponents' misses", "NYK grabs 2.3 percentage points fewer of its opponents' misses"],
    ['usage', "the two players' combined share of NYK's plays is 2.3 percentage points higher", "the two players' combined share of NYK's plays is 2.3 percentage points lower"],
    ['opp_efg_pct', "NYK's opponents' effective field goal % is 2.3 percentage points higher", "NYK's opponents' effective field goal % is 2.3 percentage points lower"],
  ];

  it('covers all eleven stats', () => {
    expect(cases.map((c) => c[0]).sort()).toEqual(Object.keys(ROTATION_STAT_META).sort());
  });

  it.each(cases)('%s reads correctly in both directions', (stat, up, down) => {
    expect(at(stat, 2.3)).toBe(`${lead} ${up}${tail}`);
    expect(at(stat, -2.3)).toBe(`${lead} ${down}${tail}`);
  });

  it('reads a value that rounds to zero as about the same', () => {
    expect(at('def_rating', 0.04)).toBe(`${lead} NYK's defensive rating is about the same as when they aren't (adjusted).`);
  });

  it('keeps the signed figures line alongside the sentence', () => {
    expect(rotationCardSentence('NYK', defCard)).toBe(`${lead} NYK allows 4.5 fewer points per 100 possessions${tail}`);
    expect(adjustedRawText(defCard)).toBe('adjusted -4.5 (raw -6.1) points per 100 possessions');
  });

  it('renders the per-stat wording on the card', () => {
    render(<RotationCards team="NYK" cards={nyk} />);
    const card = screen.getAllByTestId('rotation-card').find((el) => el.getAttribute('data-stat') === 'def_rating')!;
    expect(within(card).getByTestId('rotation-card-sentence')).toHaveTextContent('NYK allows 4.5 fewer points per 100 possessions');
    expect(within(card).getByTestId('rotation-card-interval')).toHaveTextContent('-8.2 to -0.9');
  });
});
