import { renderToStaticMarkup } from 'react-dom/server';
import { describe, expect, it } from 'vitest';
import DisplayPage from '../app/display/page';
import CommunityDisplayPage from '../app/display/community/page';
import { BoardPreviewContext } from '../hooks/use-board-state';
import { buildContentPreview } from '../lib/board-preview';
import { defaultDisplayState, type ContentItem } from '../lib/masjid-types';

const notice: ContentItem = {
  id: 7,
  type: 'JANAZAH',
  displayProfile: 'MAIN',
  zone: 'IMPORTANT',
  title: 'PREVIEW-ONLY-TITLE',
  subtitle: '',
  body: '',
  imageUrl: '',
  icon: 'megaphone',
  qrUrl: '',
  details: { deceasedName: 'PREVIEW-ONLY-NAME' },
  enabled: false,
  archived: true,
  sortOrder: 10,
  displayDuration: 12,
  startAt: '2030-01-01T10:00',
  endAt: '',
  recurringWeekdays: [],
  priority: 'NORMAL',
  takeover: false,
  createdAt: '',
  updatedAt: '',
};

describe('actual TV renderers in preview', () => {
  it('shows a configured countdown in the community panel', () => {
    const state = {
      ...defaultDisplayState,
      settings: { ...defaultDisplayState.settings, ramadanCountdownEnabled: true, ramadanStartDate: '2000-01-03' },
    };
    const item: ContentItem = { ...notice, type: 'EXTERNAL_POSTER', zone: 'IMPORTANT' };
    const html = renderToStaticMarkup(
      <BoardPreviewContext.Provider value={{ state, profile: 'MAIN', item }}>
        <DisplayPage />
      </BoardPreviewContext.Provider>,
    );
    expect(html).toContain('RAMADAN IS IN');
    expect(html).toContain('<strong>2</strong>');
  });

  it('keeps the countdown hidden when the switch is off', () => {
    const state = {
      ...defaultDisplayState,
      settings: { ...defaultDisplayState.settings, ramadanCountdownEnabled: false, ramadanStartDate: '2000-01-03' },
    };
    const item: ContentItem = { ...notice, type: 'EXTERNAL_POSTER', zone: 'IMPORTANT' };
    const html = renderToStaticMarkup(
      <BoardPreviewContext.Provider value={{ state, profile: 'MAIN', item }}>
        <DisplayPage />
      </BoardPreviewContext.Provider>,
    );
    expect(html).not.toContain('RAMADAN IS IN');
  });
  it('places the active hadith alongside a featured programme', () => {
    const state = {
      ...defaultDisplayState,
      programmes: [{ ...defaultDisplayState.programmes[0], active: true, featured: true, archived: false, displayFrom: '', displayUntil: '', recurringWeekdays: [] }],
      settings: { ...defaultDisplayState.settings, tickerMode: 'HADITH' as const },
      hadith: [{ id: 1, arabic: 'ARABIC-HADITH', translation: 'HADITH-TRANSLATION', reference: 'REFERENCE', narrator: '', active: true, sortOrder: 0 }],
    };
    const html = renderToStaticMarkup(
      <BoardPreviewContext.Provider value={{ state, profile: 'MAIN', item: { ...notice, type: 'EXTERNAL_POSTER', zone: 'COMMUNITY' } }}>
        <DisplayPage />
      </BoardPreviewContext.Provider>,
    );
    expect(html).toContain('programme-hadith');
    expect(html.match(/HADITH-TRANSLATION/g)).toHaveLength(1);
  });
  it('shows a main Janazah in the feature without duplicating it in its stored info zone', () => {
    const preview = buildContentPreview(defaultDisplayState, notice);
    const html = renderToStaticMarkup(
      <BoardPreviewContext.Provider value={preview}>
        <DisplayPage />
      </BoardPreviewContext.Provider>,
    );
    expect(html.match(/PREVIEW-ONLY-NAME/g)).toHaveLength(1);
    expect(html).not.toContain('<h3>PREVIEW-ONLY-TITLE</h3>');
  });

  it('shows the selected expired community poster instead of the first published poster', () => {
    const selected: ContentItem = {
      ...notice,
      type: 'EXTERNAL_POSTER',
      displayProfile: 'COMMUNITY',
      zone: 'COMMUNITY_POSTERS',
      imageUrl: '/SELECTED-POSTER.webp',
    };
    const state = {
      ...defaultDisplayState,
      contentItems: [
        {
          ...selected,
          id: 4,
          imageUrl: '/OTHER-POSTER.webp',
          enabled: true,
          archived: false,
          startAt: '',
        },
      ],
    };
    const preview = buildContentPreview(state, selected);
    const html = renderToStaticMarkup(
      <BoardPreviewContext.Provider value={preview}>
        <CommunityDisplayPage />
      </BoardPreviewContext.Provider>,
    );
    expect(html).toContain('/SELECTED-POSTER.webp');
    expect(html).not.toContain('/OTHER-POSTER.webp');
  });

  it.each([
    ['campaign URL', 'https://campaign.example/donate', '', ''],
    ['campaign image', 'https://campaign.example/donate', '/campaign-qr.png', '/campaign-qr.png'],
    ['default image', '', '', '/default-qr.png'],
  ])('uses the %s for the donation campaign', (_, qrUrl, imageUrl, expectedImage) => {
    const state = {
      ...defaultDisplayState,
      donation: { ...defaultDisplayState.donation, qrImageUrl: '/default-qr.png' },
    };
    const campaign: ContentItem = { ...notice, type: 'DONATION', zone: 'DONATE', qrUrl, imageUrl };
    const preview = buildContentPreview(state, campaign);
    const html = renderToStaticMarkup(
      <BoardPreviewContext.Provider value={preview}>
        <DisplayPage />
      </BoardPreviewContext.Provider>,
    );
    const donationQr = html.match(/<img[^>]*src="([^"]+)"[^>]*alt="Donation QR code"/)?.[1] ?? '';
    expect(donationQr).toBe(expectedImage);
  });
});
