import {
  Box,
  Button,
  LabeledList,
  NoticeBox,
  NumberInput,
  ProgressBar,
  Section,
  Stack,
} from 'tgui-core/components';
import type { BooleanLike } from 'tgui-core/react';

import { useBackend } from '../backend';
import { Window } from '../layouts';

type Data = {
  missing?: BooleanLike;
  quiet_phase?: 'entering' | 'quiet' | 'recovering';
  quiet_available?: BooleanLike;
  quiet_seconds?: number;
  electric?: BooleanLike;
  leaking?: BooleanLike;
  active: BooleanLike;
  tripped: BooleanLike;
  overdrive: BooleanLike;
  interlock: BooleanLike;
  auto: BooleanLike;
  level: number;
  max_level: number;
  target: number;
  output: number;
  thermal_status: string;
  thrust_block_reason: string | null;
  temperature: number;
  working_temperature: number;
  warning_temperature: number;
  trip_temperature: number;
  restart_temperature: number;
  damage_temperature: number;
  critical_temperature: number;
  chamber_heat: number;
  coolant_heat?: number;
  power: number;
  fuel_flow: number;
  injection_limit: number;
  injection_max: number;
  grid: BooleanLike;
  batteries: { charge: number; charging: BooleanLike; input: number }[];
  exhaust_pressure: number;
  room_temperature: number | null;
  radiation: number;
  fuel: { name: string; amount: number; capacity: number; unit?: string }[];
  /** Installation-specific names for the fuel injector and the outlet line. */
  fuel_label?: string;
  exhaust_label?: string;
};

export const StationTraumaFusionCore = () => {
  const { data } = useBackend<Data>();
  if (data.missing) {
    return (
      <Window width={560} height={data.quiet_phase ? 200 : 140}>
        <Window.Content>
          <NoticeBox>Термоядерное ядро корабля не найдено</NoticeBox>
          {!!data.quiet_phase && <QuietRunning />}
        </Window.Content>
      </Window>
    );
  }
  return (
    <Window width={720} height={600}>
      <Window.Content scrollable>
        <Stack>
          <Stack.Item grow>
            <Reaction />
          </Stack.Item>
          <Stack.Item width="300px">
            <QuietRunning />
            <Grid />
            <Safety />
          </Stack.Item>
        </Stack>
      </Window.Content>
    </Window>
  );
};

function QuietRunning() {
  const { act, data } = useBackend<Data>();
  const phase = data.quiet_phase;
  const enabled = phase === 'entering' || phase === 'quiet';
  const seconds = Math.ceil(data.quiet_seconds ?? 0);
  const status = {
    entering: 'Отключение оборудования',
    quiet: 'Малый ход · работают критические системы',
    recovering: 'Восстановление питания',
  };
  return (
    <Section
      title="Тихий режим"
      buttons={
        <Button
          selected={enabled}
          disabled={phase === 'recovering' || (!enabled && !data.quiet_available)}
          onClick={() => act('quiet_running', { enabled: enabled ? 0 : 1 })}
        >
          {enabled ? 'Выйти' : 'Включить'}
        </Button>
      }
    >
      {phase
        ? status[phase]
        : data.quiet_available
          ? 'Отключит свет, оборудование и боевые системы'
          : 'Недоступен при текущем состоянии корабля'}
      {seconds > 0 && ` · ${seconds} с`}
    </Section>
  );
}

function Reaction() {
  const { act, data } = useBackend<Data>();
  return (
    <Section
      title={data.electric ? 'Нагрев плазмы' : 'Реакция'}
      buttons={
        <Button
          icon="power-off"
          selected={data.active}
          disabled={!!data.tripped}
          onClick={() => act('power')}
        >
          {data.active ? 'Остановить' : 'Запустить'}
        </Button>
      }
    >
      {!!data.tripped && (
        <NoticeBox danger>
          Аварийная остановка. Повторный пуск при {data.restart_temperature} °C
          или ниже.
        </NoticeBox>
      )}
      {!!data.overdrive && (
        <NoticeBox>
          {data.electric
            ? 'Форсаж с мостика: повышенный расход плазмы и электричества'
            : 'Форсаж с мостика: повышенный расход топлива'}
        </NoticeBox>
      )}
      {!!data.leaking && (
        <NoticeBox danger>Разгерметизация блока: утечка плазмы!</NoticeBox>
      )}
      <LabeledList>
        <LabeledList.Item label="Состояние">
          {data.thermal_status}
        </LabeledList.Item>
        <LabeledList.Item label="Допуск тяги">
          {data.thrust_block_reason ?? 'Ядро готово'}
        </LabeledList.Item>
        <LabeledList.Item label="Режим">
          <Button selected={data.auto} onClick={() => act('auto')}>
            Автоматический
          </Button>
          <Button selected={!data.auto} onClick={() => act('auto')}>
            Ручной
          </Button>
        </LabeledList.Item>
        <LabeledList.Item label="Мощность (задание)">
          <NumberInput
            value={data.level}
            disabled={!!data.auto}
            minValue={0}
            maxValue={data.max_level}
            step={5}
            unit="%"
            onChange={(value) => act('level', { value })}
          />{' '}
          {data.level > 100 && !data.auto && (
            <Box inline color="average">
              перегрузка
            </Box>
          )}
        </LabeledList.Item>
        <LabeledList.Item label={data.electric ? 'Задание нагревателя' : 'Цель реакции'}>
          {data.target} %
        </LabeledList.Item>
        <LabeledList.Item label="Отдача">
          <ProgressBar
            value={data.output / data.max_level}
            ranges={{
              good: [-Infinity, 100 / data.max_level],
              average: [100 / data.max_level, Infinity],
            }}
          >
            {data.output} %
          </ProgressBar>
        </LabeledList.Item>
        <LabeledList.Item label="Температура">
          <ProgressBar
            value={data.temperature / data.critical_temperature}
            ranges={{
              good: [
                data.working_temperature / data.critical_temperature,
                data.warning_temperature / data.critical_temperature,
              ],
              average: [
                data.warning_temperature / data.critical_temperature,
                data.trip_temperature / data.critical_temperature,
              ],
              bad: [data.trip_temperature / data.critical_temperature, Infinity],
            }}
          >
            {data.temperature} °C
          </ProgressBar>
        </LabeledList.Item>
        <LabeledList.Item
          label={
            data.fuel_label ??
            (data.electric ? 'Подача плазмы' : 'Впрыск трития')
          }
        >
          {data.fuel_flow} моль/с, предел{' '}
          <NumberInput
            value={data.injection_limit}
            minValue={0}
            maxValue={data.injection_max}
            step={0.1}
            unit="моль/с"
            onChange={(value) => act('injection', { value })}
          />
        </LabeledList.Item>
        {data.fuel.map((gauge) => (
          <LabeledList.Item key={gauge.name} label={`Запас: ${gauge.name}`}>
            <ProgressBar
              value={gauge.capacity ? gauge.amount / gauge.capacity : 0}
              ranges={{
                good: [0.5, Infinity],
                average: [0.2, 0.5],
                bad: [-Infinity, 0.2],
              }}
            >
              {gauge.amount} {gauge.unit ?? 'моль'}
            </ProgressBar>
          </LabeledList.Item>
        ))}
        <LabeledList.Item
          label={
            data.exhaust_label ??
            (data.electric ? 'Магистраль плазмы' : 'Магистраль гелия')
          }
        >
          {data.exhaust_pressure} кПа
        </LabeledList.Item>
      </LabeledList>
    </Section>
  );
}

function Grid() {
  const { data } = useBackend<Data>();
  return (
    <Section title="Электросеть">
      {!data.grid && (
        <NoticeBox>
          {data.electric
            ? 'Под блоком нет кабеля: нагреватель не получает питание'
            : 'Под ядром нет кабеля: питание в сеть не идёт'}
        </NoticeBox>
      )}
      <LabeledList>
        <LabeledList.Item label={data.electric ? 'Потребление' : 'Выработка'}>
          {data.power} кВт
        </LabeledList.Item>
        {data.batteries.map((battery, index) => (
          <LabeledList.Item key={index} label={`СМЕС ${index + 1}`}>
            <ProgressBar
              value={battery.charge / 100}
              ranges={{
                good: [0.5, Infinity],
                average: [0.2, 0.5],
                bad: [-Infinity, 0.2],
              }}
            >
              {battery.charge} %{' '}
              {battery.charging ? `· заряд ${battery.input} кВт` : ''}
            </ProgressBar>
          </LabeledList.Item>
        ))}
      </LabeledList>
    </Section>
  );
}

function Safety() {
  const { act, data } = useBackend<Data>();
  return (
    <Section title="Безопасность">
      <LabeledList>
        <LabeledList.Item label="Аварийная блокировка">
          <Button.Confirm
            color={data.interlock ? 'good' : 'bad'}
            confirmContent={data.interlock ? 'Снять защиту?' : 'Включить?'}
            onClick={() => act('interlock')}
          >
            {data.interlock ? 'Включена' : 'Отключена'}
          </Button.Confirm>
        </LabeledList.Item>
        <LabeledList.Item label="Готовность / отсечка">
          {data.working_temperature} / {data.trip_temperature} °C
        </LabeledList.Item>
        <LabeledList.Item label="Повреждение / разрыв">
          {data.damage_temperature} / {data.critical_temperature} °C
        </LabeledList.Item>
        <LabeledList.Item label="Теплообмен с камерой">
          {data.chamber_heat
            ? `${Math.abs(data.chamber_heat)} кВт ${data.chamber_heat > 0 ? 'в камеру' : 'из камеры'}`
            : '0 кВт'}
        </LabeledList.Item>
        {data.coolant_heat !== undefined && (
          <LabeledList.Item label="Отвод тепла в контур">
            {data.coolant_heat} кВт
          </LabeledList.Item>
        )}
        <LabeledList.Item label="Радиация">
          {data.radiation ? `до ${data.radiation} клеток` : 'нет'}
        </LabeledList.Item>
        <LabeledList.Item label="Температура отсека">
          {data.room_temperature ?? '—'} °C
        </LabeledList.Item>
      </LabeledList>
      {!data.interlock && (
        <NoticeBox danger mt={1}>
          Без блокировки перегретый {data.electric ? 'блок' : 'реактор'} не
          остановится и может взорваться
        </NoticeBox>
      )}
    </Section>
  );
}
