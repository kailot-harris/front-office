import React from 'react';
import { describe, it, expect } from 'vitest';
import { render, screen } from '@testing-library/react';
import { TeamLink, teamPageHref } from '@/components/teamPage/TeamLink';

describe('TeamLink (front-office#286)', () => {
  it('links a known team to /teams/<TEAM>', () => {
    render(<TeamLink team="ny">New York Liberty</TeamLink>);
    const a = screen.getByRole('link', { name: 'New York Liberty' });
    expect(a.getAttribute('href')).toContain('/teams/NY');
    expect(a.getAttribute('data-team-link')).toBe('NY');
    expect(teamPageHref('gs')).toBe('/teams/GS');
  });

  it('renders unknown or missing codes as plain text', () => {
    render(
      <>
        <TeamLink team="XXX">Unknown</TeamLink>
        <TeamLink team={null}>Nobody</TeamLink>
      </>,
    );
    expect(screen.queryByRole('link')).toBeNull();
    expect(document.body.textContent).toContain('Unknown');
  });
});
