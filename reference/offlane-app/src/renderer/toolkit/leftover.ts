// The words that offer a recording the app didn't finish when it last ran.
// Pure, so they can be tested without a page.

/** Whether two times fall on the same day where the person is. */
const sameDay = (a: Date, b: Date) =>
  a.getFullYear() === b.getFullYear() &&
  a.getMonth() === b.getMonth() &&
  a.getDate() === b.getDate();

/**
 * "A recording from 10:42 wasn’t saved. Keep it?", with "yesterday at" or
 * the date ("20 Nov at") when it wasn't today. `when` and `now` are in
 * milliseconds; `locale` is the person's own unless a test gives one.
 */
export function leftoverQuestion(
  when: number,
  now = Date.now(),
  locale?: string,
) {
  const started = new Date(when);
  const today = new Date(now);
  const yesterday = new Date(now);
  yesterday.setDate(yesterday.getDate() - 1);
  const time = started.toLocaleTimeString(locale, {
    hour: 'numeric',
    minute: '2-digit',
  });
  const day = sameDay(started, today)
    ? ''
    : sameDay(started, yesterday)
      ? 'yesterday at '
      : `${started.toLocaleDateString(locale, {
          day: 'numeric',
          month: 'short',
          ...(started.getFullYear() !== today.getFullYear() && {
            year: 'numeric',
          }),
        })} at `;
  return `A recording from ${day}${time} wasn’t saved. Keep it?`;
}
