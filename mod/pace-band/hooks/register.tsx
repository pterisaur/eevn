import type { Register } from 'claude-code'

const COLORS: Record<string, string> = {
  behind: '#54A2FF',
  onPace: '#C280FF',
  ahead: '#FF5C7C',
  farAhead: '#FF5C7C',
}

const WORDS: Record<string, string> = {
  behind: 'behind pace',
  onPace: 'on pace',
  ahead: 'ahead of pace',
  farAhead: 'far ahead of pace',
  offDay: 'day off',
  newMonth: 'new month',
  capUsedUp: 'cap used up',
}

type StatusFile = {
  state?: string
  stale?: boolean
  today?: { leftDollars?: number | null; allowanceDollars?: number | null }
}

const money = (n: number) => `$${Math.round(Math.abs(n))}`

export const register: Register = on => {
  on('ui.render', { component: 'AbovePrompt' }, async ($, e, next) => {
    if (e.props.hasSurvey) {
      return next(e)
    }

    const home = await $.env.get('HOME')
    if (!home) {
      return next(e)
    }

    let status: StatusFile
    try {
      const text = await $.fs.read(`${home}/Library/Application Support/Takti/status.json`)
      status = JSON.parse(text as string) as StatusFile
    } catch {
      return next(e)
    }

    const state = status.state ?? 'noData'
    const words = WORDS[state]
    const left = status.today?.leftDollars
    if (!words) {
      return next(e)
    }

    const amount =
      typeof left === 'number'
        ? left >= 0
          ? `${money(left)} left today`
          : `${money(left)} over today`
        : words
    const detail = typeof left === 'number' ? ` • ${words}` : ''
    const stale = status.stale ? ' (stale)' : ''

    const { Box, Text } = $.ui.resolve(e)

    return (
      <Box>
        <Text color={COLORS[state]} dimColor={!COLORS[state] || !!status.stale}>
          Claude budget {amount}
          {detail}
          {stale}
        </Text>
      </Box>
    )
  })
}
