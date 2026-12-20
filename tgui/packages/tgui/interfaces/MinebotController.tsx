import { useState } from 'react';
import {
  Box,
  Button,
  LabeledList,
  NoticeBox,
  ProgressBar,
  Section,
} from 'tgui-core/components';
import { useBackend } from '../backend';
import { Window } from '../layouts';

interface Minebot {
  id: string;
  callsign: string | null;
  advanced: boolean;
  freeCapacity: number;
  capacity: number;
  hp: number;
  maxHp: number;
  ore: number;
  activity: string;
  order: string;
  stance: string;
  position: string;
  team: number;
  distance: number;
  direction: number;
  modules: string[];
  slots: number;
  kits: string[];
  cargo: Record<string, number>;
  priorities: { key: string; name: string; value: number }[];
  logistics: boolean;
  home: string | null;
}

interface Data {
  bots: Minebot[];
  foreignBots: string[];
  offline: number;
}
const directions: Record<number, string> = {
  0: 'здесь',
  1: 'С',
  2: 'Ю',
  4: 'В',
  8: 'З',
  5: 'СВ',
  6: 'ЮВ',
  9: 'СЗ',
  10: 'ЮЗ',
};
const stances: Record<string, string> = {
  passive: 'Уклонение',
  defensive: 'Самооборона',
  aggressive: 'Атака',
};
const orders: Record<string, string> = {
  'follow me': 'За мной',
  mine: 'Копать',
  collect: 'Сбор',
  stop: 'Стоп',
  drop: 'Выгрузить',
  regroup: 'Ко мне',
};
const more: Record<string, string> = {
  'mine here': 'Копать здесь',
  guard: 'Охранять',
  'protect me': 'Защищать',
  retreat: 'Отступить',
  stay: 'Стоять',
  wander: 'Патруль',
  'set home': 'Задать базу',
  return: 'На базу',
  deliver: 'Доставить',
  shutdown: 'Отключить',
};

function Orders({
  id,
  team = 0,
  commands = orders,
  current,
}: {
  id: string;
  team?: number;
  commands?: Record<string, string>;
  current?: string;
}) {
  const { act } = useBackend<Data>();
  return (
    <Box mt={0.5}>
      {Object.entries(commands).map(([command, label]) => (
        <Button
          key={command}
          selected={current === command}
          onClick={() => act('command', { id, team, command })}
        >
          {label}
        </Button>
      ))}
    </Box>
  );
}

function Drone({ bot }: { bot: Minebot }) {
  const { act } = useBackend<Data>();
  const [expanded, setExpanded] = useState(false);
  const { id } = bot;
  return (
    <Section
      title={`${bot.callsign ? `${bot.callsign} / ` : ''}${id}${bot.advanced ? ' Mk II' : ''}`}
      buttons={
        <Box color="label">
          {bot.distance} м · {directions[bot.direction]} ({bot.position})
        </Box>
      }
    >
      <LabeledList>
        <LabeledList.Item label="Состояние">
          <Box inline color={bot.activity === 'бой' ? 'bad' : 'good'}>
            {bot.activity}
          </Box>{' '}
          / {stances[bot.stance]} /{' '}
          {bot.team ? `Группа ${bot.team}` : 'Без группы'}
        </LabeledList.Item>
        <LabeledList.Item label="Корпус">
          <ProgressBar
            value={bot.hp / bot.maxHp}
            ranges={{
              good: [0.65, 1],
              average: [0.3, 0.65],
              bad: [-Infinity, 0.3],
            }}
          >
            {bot.hp} / {bot.maxHp}
          </ProgressBar>
        </LabeledList.Item>
        <LabeledList.Item label="Груз">
          {bot.ore} ед.{' '}
          {!!bot.logistics && ` • Разгрузка: ${bot.home || 'не задана'}`}
        </LabeledList.Item>
        <LabeledList.Item label="Модули">
          {bot.modules.length}/{bot.slots} • {bot.modules.join(', ') || 'Нет'}
        </LabeledList.Item>
        <LabeledList.Item label="Акселератор">
          Свободно {bot.freeCapacity}% из {bot.capacity}%
        </LabeledList.Item>
      </LabeledList>
      <Orders id={id} current={bot.order} />
      <Button
        mt={0.5}
        icon={expanded ? 'chevron-up' : 'chevron-down'}
        onClick={() => setExpanded(!expanded)}
      >
        Управление и диагностика
      </Button>
      {expanded && (
        <Section>
          <Button icon="pen" onClick={() => act('rename', { id })}>
            Позывной
          </Button>
          {[0, 1, 2, 3, 4].map((value) => (
            <Button
              key={value}
              selected={bot.team === value}
              onClick={() => act('team', { id, value })}
            >
              {value ? `Группа ${value}` : 'Без группы'}
            </Button>
          ))}
          <Orders id={id} commands={stances} current={bot.stance} />
          <Orders id={id} commands={more} current={bot.order} />
          <Box mt={1}>
            Грузовой отсек —{' '}
            {Object.entries(bot.cargo)
              .map(([label, n]) => `${label} × ${n}`)
              .join(', ') || 'пусто'}
          </Box>
          <Box mt={0.5}>Модификации — {bot.kits.join(', ') || 'нет'}</Box>
          {bot.priorities.length > 0 && (
            <Section
              title="Приоритеты добычи"
              buttons={
                <Button.Confirm onClick={() => act('copy', { id })}>
                  На все сканеры
                </Button.Confirm>
              }
            >
              <LabeledList>
                {bot.priorities.map(({ key, name, value }) => (
                  <LabeledList.Item label={name} key={key}>
                    {['Пропускать', 'Обычный', 'Высокий'].map(
                      (label, index) => (
                        <Button
                          selected={value === index}
                          key={label}
                          onClick={() =>
                            act('priority', { id, key, value: index })
                          }
                        >
                          {label}
                        </Button>
                      ),
                    )}
                  </LabeledList.Item>
                ))}
              </LabeledList>
            </Section>
          )}
        </Section>
      )}
    </Section>
  );
}

export function MinebotController() {
  const { act, data } = useBackend<Data>();
  const { bots, foreignBots, offline } = data;
  const [team, setTeam] = useState(0);
  return (
    <Window width={600} height={560}>
      <Window.Content scrollable>
        {offline > 0 && (
          <NoticeBox>Нет сигнала. Вне зоны связи: {offline}.</NoticeBox>
        )}
        {foreignBots.length > 0 && (
          <Section title="Перехват управления">
            {foreignBots.map((id) => (
              <Button.Confirm
                key={id}
                color="bad"
                icon="unlock"
                onClick={() => act('takeover', { id })}
              >
                {id}
              </Button.Confirm>
            ))}
          </Section>
        )}
        {!bots.length && !offline && (
          <NoticeBox>
            Нет привязанных ботов. Активируйте шахтёрский куб.
          </NoticeBox>
        )}
        {bots.length > 0 && (
          <Section title="Отряд">
            {[0, 1, 2, 3, 4].map((value) => (
              <Button
                key={value}
                selected={team === value}
                onClick={() => setTeam(value)}
              >
                {value ? `Группа ${value}` : `Все боты (${bots.length})`}
              </Button>
            ))}
            <Orders id="all" team={team} />
            <Orders id="all" team={team} commands={stances} />
            <Orders
              id="all"
              team={team}
              commands={{
                'set home': 'Задать базу',
                deliver: 'Доставить',
                return: 'На базу',
              }}
            />
          </Section>
        )}
        {bots
          .filter((bot) => !team || bot.team === team)
          .map((bot) => (
            <Drone key={bot.id} bot={bot} />
          ))}
      </Window.Content>
    </Window>
  );
}
