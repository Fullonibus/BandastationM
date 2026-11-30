import { Button } from 'tgui-core/components';

import { useBackend } from '../../backend';
import {
  BiosignatureGlyph,
  HullGlyph,
  HumanBiosignatureGlyph,
  JumpPointGlyph,
  PlanetGlyph,
  RuinGlyph,
  SpaceWormGlyph,
  StationGlyph,
  ZoneArt,
} from './DisplayArt';
import {
  closestApproach,
  contactName,
  distanceLabel,
  type NavigationData,
  speedLabel,
} from './types';

type Props = {
  data: NavigationData;
  focusedContact: number | null;
};

/** Compass bearing from the hull to a point, clockwise from north. */
function bearing(data: NavigationData, x: number, y: number) {
  const angle = (Math.atan2(x - data.x, y - data.y) * 180) / Math.PI;
  return `${Math.round((angle + 360) % 360)}°`;
}

/** Sensor readout of the selected target: what it reads as, where it lies and how it moves. */
export function Scanner({ data, focusedContact }: Props) {
  const { act } = useBackend();
  const distance = (value: number) => distanceLabel(value, data.au_scale);
  const contact =
    focusedContact !== null
      ? data.ship_contacts.find((record) => record.id === focusedContact)
      : undefined;
  const rescueBearing =
    contact?.fauna?.kind === 'human' &&
    data.rescue_bearing?.contact_id === contact.id
      ? data.rescue_bearing
      : null;
  const site =
    focusedContact === null
      ? data.routes.find(
          (route) => route.id === (data.inspected || data.selected),
        )
      : undefined;
  const rows: [string, string][] = [];
  if (contact) {
    const approach = closestApproach(data, contact);
    rows.push(
      ['ДИСТ', distance(Math.hypot(contact.x - data.x, contact.y - data.y))],
      ['ПЕЛ', bearing(data, contact.x, contact.y)],
    );
    if (contact.vx !== undefined && contact.vy !== undefined)
      rows.push(
        ['СКОР', speedLabel(Math.hypot(contact.vx, contact.vy), data.au_scale)],
        [
          'ОТН',
          speedLabel(
            Math.hypot(contact.vx - data.vx, contact.vy - data.vy),
            data.au_scale,
          ),
        ],
      );
    if (approach)
      rows.push([
        contact.age >= 20 ? 'CPA*' : 'CPA',
        approach.time > 0
          ? `${distance(approach.distance)} / ${Math.round(approach.time)} с`
          : 'Расходимся',
      ]);
    rows.push(
      [
        'КАНАЛ',
        contact.mode === 'signal'
          ? 'СВЯЗЬ'
          : contact.mode === 'passive'
            ? 'ПАСС'
            : 'АКТ',
      ],
      ['ДАВН', `${Math.round(contact.age)} с`],
    );
  } else if (site) {
    rows.push(
      ['ДИСТ', distance(site.distance)],
      ['ПЕЛ', bearing(data, site.x, site.y)],
    );
    const planet = data.planet;
    if (site.kind === 'planet' && data.planet_look)
      rows.push(['ВИД', data.planet_look]);
    if (site.kind === 'planet' && planet) {
      if (planet.atmosphere) rows.push(['АТМ', planet.atmosphere]);
      if (planet.temperature !== undefined)
        rows.push(['ТЕМП', `${Math.round(planet.temperature - 273.15)} °C`]);
      if (planet.breathable !== undefined)
        rows.push(['СРЕДА', planet.breathable ? 'Пригодна' : 'EVA']);
      if (planet.modifiers?.length)
        rows.push(['ОСОБ', planet.modifiers.join(', ')]);
      if (planet.caves) rows.push(['ПЕЩ', planet.caves]);
      if (planet.ore) rows.push(['РУДА', planet.ore]);
    } else if (site.kind === 'planet') {
      rows.push(['СКАН', 'Не исследована']);
    }
    if (site.failed) rows.push(['СИГНАЛ', 'Потерян']);
  }
  if (!rows.length) {
    return <p className="SpaceNavigation__help">Выберите цель</p>;
  }
  return (
    <div className="SpaceNavigation__routes SpaceNavigation__scanner">
      <figure className="SpaceNavigation__scanner-preview">
        <svg
          viewBox="0 0 200 132"
          role="img"
          aria-label={
            contact
              ? contact.fauna
                ? contactName(contact)
                : 'Схематичное изображение корабля'
              : site?.kind === 'planet'
                ? 'Схематичное изображение планеты'
                : 'Схематичное изображение объекта'
          }
        >
          <path
            d="M12 18v-8h12M176 10h12v8M188 110v8h-12M24 118H12v-8M100 8v116M8 66h184"
            fill="none"
            stroke="#527e6e"
            strokeWidth=".5"
            strokeDasharray="2 3"
          />
          <g
            transform="translate(100 66)"
            color={contact?.fauna?.dead ? '#a9aca7' : '#b8d8b8'}
          >
            {contact?.fauna?.kind === 'worm' ? (
              <SpaceWormGlyph />
            ) : contact?.fauna?.kind === 'human' ? (
              <HumanBiosignatureGlyph />
            ) : contact?.fauna ? (
              <g transform="scale(4.5)">
                <BiosignatureGlyph dead={!!contact.fauna.dead} />
              </g>
            ) : contact ? (
              <g transform="scale(3)">
                <HullGlyph outline={contact.outline} filled />
              </g>
            ) : site?.kind === 'planet' ? (
              <PlanetGlyph
                radius={46}
                kind={
                  data.celestial_bodies?.find(
                    (body) => Math.hypot(body.x - site.x, body.y - site.y) < 1,
                  )?.kind || 'barren'
                }
              />
            ) : site?.kind === 'station' ? (
              <g transform="scale(2.8)">
                <StationGlyph />
              </g>
            ) : site?.kind === 'jump' ? (
              <g transform="scale(3)">
                <JumpPointGlyph />
              </g>
            ) : site?.type === 'Астероиды' ? (
              <ZoneArt kind="asteroids" radius={48} />
            ) : (
              <g transform="scale(1.25)">
                <RuinGlyph />
              </g>
            )}
          </g>
        </svg>
        <figcaption>
          <strong>
            {contact
              ? `К${contact.id} / ${contactName(contact, 'НЕТ ОТВЕТА')}`
              : site?.kind === 'signal' && !site.sos
                ? site.type
                : site?.name}
          </strong>
          {contact?.identity && <small>{contact.identity.faction}</small>}
        </figcaption>
      </figure>
      {contact?.fauna && (
        <Button
          className="SpaceNavigation__approach-biosignature"
          icon="location-arrow"
          disabled={!data.can_approach_biosignature}
          onClick={() =>
            act('approach_biosignature', {
              value: contact.id,
              revision: data.control_revision,
            })
          }
        >
          Подлететь
        </Button>
      )}
      {rescueBearing && (
        <section className="SpaceNavigation__rescue-bearing" aria-live="polite">
          <h3>Пеленг на цель</h3>
          <p>{rescueBearing.route}</p>
          {rescueBearing.exit && <small>{rescueBearing.exit}</small>}
        </section>
      )}
      <div role="list">
        {rows.map(([label, value]) => (
          <div
            key={label}
            role="listitem"
            className="SpaceNavigation__compartment"
            title={
              label === 'CPA*'
                ? 'Устаревшая отметка: прогноз сближения неточен'
                : value
            }
          >
            <span>{label}</span>
            <span>{value}</span>
          </div>
        ))}
      </div>
    </div>
  );
}
