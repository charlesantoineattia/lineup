import { screen } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { beforeEach, describe, expect, it } from 'vitest';
import { dataStrings, frenchLeft, inEnglish } from '../../test/english';
import { fixtures } from '../../test/fixtures';
import { mockFetch, renderApp, signIn, type MockRoutes } from '../../test/renderApp';
import { graphFixture, mockCanvas, noteFixture, withAssistantFacts } from './testing';

const searchBody = {
  q: 'tuesdays',
  hits: [
    { id: 'acme-deploy-window', title: 'Acme deploys only on Tuesdays', type: 'decision', space: 'pro', expired: false, score: 0.03, snippet: 'x' },
    { id: 'acme-rollback', title: 'How to roll back a widgets release', type: 'project', space: 'pro', expired: false, score: 0.02, snippet: 'Not on «Tuesdays» either.' },
  ],
};

// Two-letter data ("pr", the space codes) would be cut out of English words ("April" leaving "il").
const data = dataStrings(graphFixture(), noteFixture(), searchBody, fixtures.overview).filter((text) => text.length > 2);

function routes(extra: MockRoutes = {}): MockRoutes {
  return {
    'GET /hub/v1/overview': { body: fixtures.overview },
    'GET /hub/v1/kb/graph': { body: graphFixture() },
    'GET /hub/v1/kb/notes/acme-deploy-window': { body: noteFixture() },
    'GET /hub/v1/kb/search': { body: searchBody },
    ...extra,
  };
}

const main = () => document.querySelector('main')!;

describe('Knowledge in English', () => {
  beforeEach(() => {
    signIn();
    mockCanvas();
    inEnglish();
  });

  it('shows the map, its summary, the legend and the groups', async () => {
    mockFetch(routes());
    renderApp('/note');
    expect(await screen.findByRole('application', { name: /^Map, 262 notes, 11 groups\./ })).toBeInTheDocument();
    expect(screen.getByRole('combobox', { name: /Colour/ })).toBeInTheDocument();
    expect(screen.getByRole('button', { name: 'Overview' })).toBeInTheDocument();
    expect(screen.getByRole('button', { name: 'security, infra, 40 notes' })).toBeInTheDocument();
    expect(frenchLeft(main(), data)).toEqual([]);
  });

  it('groups by source, the assistant first', async () => {
    mockFetch(routes({ 'GET /hub/v1/kb/graph': { body: withAssistantFacts(graphFixture(), 3) } }));
    const user = userEvent.setup();
    renderApp('/note');
    await user.click(await screen.findByRole('radio', { name: 'By source' }));
    const sources = screen.getAllByRole('button').filter((b) => b.classList.contains('ksource__row'));
    expect(sources[0]).toHaveAccessibleName(/^Sam, 3 notes/);
    expect(sources[1]).toHaveAccessibleName(/^Knowledge, /);
    expect(frenchLeft(main(), data)).toEqual([]);
  });

  it('shows the list, its sorts and the filters', async () => {
    mockFetch(routes());
    const user = userEvent.setup();
    renderApp('/note');
    await user.click(await screen.findByRole('radio', { name: 'List' }));
    expect(screen.getByText('254 notes', { selector: '.klist__bar span' })).toBeInTheDocument();
    expect(frenchLeft(main(), data)).toEqual([]);
    await user.click(screen.getByText('Filters'));
    expect(screen.getByRole('checkbox', { name: 'Show expired notes' })).toBeInTheDocument();
    expect(frenchLeft(main(), data)).toEqual([]);
  });

  it('lands on a note with its body, dates and neighbours', async () => {
    mockFetch(routes());
    renderApp('/note/acme-deploy-window');
    expect(await screen.findByRole('heading', { name: 'Acme deploys only on Tuesdays' })).toBeInTheDocument();
    expect(await screen.findByText('Tuesdays', { selector: 'strong' })).toBeInTheDocument();
    expect(screen.getByText(/^Created on (1 February 2026|February 1, 2026)$/)).toBeInTheDocument();
    expect(screen.getByText(/Written by you · PR acme\/widgets#398/)).toBeInTheDocument();
    expect(screen.getByRole('heading', { name: 'Links (2)' })).toBeInTheDocument();
    expect(screen.getByRole('link', { name: /How to roll back a widgets release, cites/ })).toBeInTheDocument();
    expect(screen.getByText('0.63')).toBeInTheDocument();
    expect(screen.getByRole('application')).toHaveAccessibleName(/Selected note: Acme deploys only on Tuesdays\./);
    expect(frenchLeft(main(), data)).toEqual([]);
  });

  it('searches the titles and the text', async () => {
    mockFetch(routes());
    const user = userEvent.setup();
    renderApp('/note');
    await user.type(await screen.findByRole('searchbox', { name: 'Search Knowledge' }), 'tuesdays');
    expect(screen.getByRole('heading', { name: 'Notes' })).toBeInTheDocument();
    expect(await screen.findByText('Tuesdays', { selector: 'mark' })).toBeInTheDocument();
    expect(frenchLeft(main(), data)).toEqual([]);
  });

  it('says when nothing matches', async () => {
    mockFetch(routes({ 'GET /hub/v1/kb/search': { body: { q: 'zzz', hits: [] } } }));
    const user = userEvent.setup();
    renderApp('/note');
    await user.type(await screen.findByRole('searchbox'), 'zzz');
    expect(await screen.findByText('Nothing for “zzz”.')).toBeInTheDocument();
    expect(frenchLeft(main(), data)).toEqual([]);
  });

  it('shows the states in English: kb down, feature off, no note, layout building', async () => {
    mockFetch(routes({ 'GET /hub/v1/kb/graph': { status: 502, body: { detail: 'kb is unreachable.', code: 'upstream' } } }));
    const first = renderApp('/note');
    expect(await screen.findByText('Knowledge unavailable')).toBeInTheDocument();
    expect(frenchLeft(main(), data)).toEqual([]);
    first.unmount();

    mockFetch(routes({ 'GET /hub/v1/kb/graph': { status: 404, body: { detail: 'Not found.', code: 'not_found' } } }));
    const second = renderApp('/note');
    expect(await screen.findByText('The knowledge base isn’t turned on on the server.')).toBeInTheDocument();
    expect(frenchLeft(main(), data)).toEqual([]);
    second.unmount();

    const empty = graphFixture();
    empty.graph.nodes = [];
    empty.graph.links = [];
    empty.graph.similar = [];
    empty.graph.clusters = [];
    mockFetch(routes({ 'GET /hub/v1/kb/graph': { body: empty } }));
    const third = renderApp('/note');
    expect(await screen.findByText('No note yet.')).toBeInTheDocument();
    expect(frenchLeft(main(), data)).toEqual([]);
    third.unmount();

    const building = graphFixture();
    building.graph.layout.status = 'building';
    for (const node of building.graph.nodes) node.pos = null;
    mockFetch(routes({ 'GET /hub/v1/kb/graph': { body: building } }));
    renderApp('/note');
    expect(await screen.findByText('The map is being computed. The notes are already in the list.')).toBeInTheDocument();
    expect(frenchLeft(main(), data)).toEqual([]);
  });
});
