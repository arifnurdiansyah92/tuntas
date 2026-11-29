import {
  format,
  isSameYear,
  isThisYear,
  isToday,
  isYesterday,
  fromUnixTime,
  formatDistanceToNow,
  differenceInDays,
} from 'date-fns';
import { id as idLocale } from 'date-fns/locale';

// Dates follow the interface language. English is the default; Indonesian writes the day before the month and uses a
// 24-hour clock with a dot ("28 Nov 2026, 17.13"). App.vue sets the language whenever the UI locale changes.
const DATE_LOCALES = { id: idLocale };
let activeDateLocale = 'en';

export const setDateLocale = locale => {
  activeDateLocale = String(locale || 'en').split(/[-_]/)[0];
};

const dateFnsLocale = () => DATE_LOCALES[activeDateLocale];

const toIndonesianPattern = pattern =>
  pattern
    .replace(/h{1,2}:mm a/g, 'HH.mm')
    .replace(/(MMM|LLL) d,? /g, 'd $1 ')
    .replace(/(MMM|LLL) d$/g, 'd $1');

const formatInLocale = (date, pattern) =>
  format(
    date,
    activeDateLocale === 'id' ? toIndonesianPattern(pattern) : pattern,
    { locale: dateFnsLocale() }
  );

/**
 * Formats a Unix timestamp into a human-readable time format.
 * @param {number} time - Unix timestamp.
 * @param {string} [dateFormat='h:mm a'] - Desired format of the time.
 * @returns {string} Formatted time string.
 */
export const messageStamp = (time, dateFormat = 'h:mm a') => {
  const unixTime = fromUnixTime(time);
  return formatInLocale(unixTime, dateFormat);
};

/**
 * Provides a formatted timestamp, adjusting the format based on the current year.
 * @param {number} time - Unix timestamp.
 * @param {string} [dateFormat='MMM d, yyyy'] - Desired date format.
 * @returns {string} Formatted date string.
 */
export const messageTimestamp = (time, dateFormat = 'MMM d, yyyy') => {
  const messageTime = fromUnixTime(time);
  const now = new Date();
  const messageDate = formatInLocale(messageTime, dateFormat);
  if (!isSameYear(messageTime, now)) {
    return formatInLocale(messageTime, 'LLL d y, h:mm a');
  }
  return messageDate;
};

/**
 * Formats a Unix timestamp relative to today: the time for today, a caller-
 * supplied label for yesterday, and a date otherwise. The yesterday label is
 * passed in so the caller keeps ownership of translation.
 * @param {number} time - Unix timestamp.
 * @param {string} yesterdayLabel - Localized label shown for yesterday.
 * @returns {string} Formatted timestamp string.
 */
export const relativeDayTimestamp = (time, yesterdayLabel) => {
  const date = fromUnixTime(time);
  if (isToday(date)) return formatInLocale(date, 'h:mm a');
  if (isYesterday(date)) return yesterdayLabel;
  if (isThisYear(date)) return formatInLocale(date, 'MMM d');
  return formatInLocale(date, 'MMM d, yyyy');
};

/**
 * Converts a Unix timestamp to a relative time string (e.g., 3 hours ago).
 * Always English: shortTimestamp and the snooze helpers parse this text. Use timeAgo to show it to people.
 * @param {number} time - Unix timestamp.
 * @returns {string} Relative time string.
 */
export const dynamicTime = time => {
  const unixTime = fromUnixTime(time);
  return formatDistanceToNow(unixTime, { addSuffix: true });
};

/**
 * Relative time in the interface language ("13 minutes ago", "13 menit yang lalu").
 * @param {number|Date} time - Unix timestamp in seconds, or a Date.
 * @returns {string} Relative time string.
 */
export const timeAgo = time => {
  const date = time instanceof Date ? time : fromUnixTime(time);
  return formatDistanceToNow(date, {
    addSuffix: true,
    locale: dateFnsLocale(),
  });
};

const SHORT_TIME_UNITS = {
  en: { now: 'now', m: 'm', h: 'h', d: 'd', mo: 'mo', y: 'y' },
  id: { now: 'baru', m: 'mnt', h: 'j', d: 'hr', mo: 'bln', y: 'thn' },
};

/**
 * Compact age of a Unix timestamp in the interface language: 5m / 7h / 3d (en), 5mnt / 7j / 3hr (id).
 * @param {number} time - Unix timestamp in seconds.
 * @param {number} [nowMs=Date.now()] - The current time in milliseconds.
 * @returns {string} Short age, or '' without a timestamp.
 */
export const shortTimeAgo = (time, nowMs = Date.now()) => {
  if (!time) return '';
  const units = SHORT_TIME_UNITS[activeDateLocale] || SHORT_TIME_UNITS.en;
  const minutes = Math.floor(Math.max(0, nowMs / 1000 - time) / 60);
  if (minutes < 1) return units.now;
  if (minutes < 60) return `${minutes}${units.m}`;
  const hours = Math.floor(minutes / 60);
  if (hours < 24) return `${hours}${units.h}`;
  const days = Math.floor(hours / 24);
  if (days < 30) return `${days}${units.d}`;
  const months = Math.floor(days / 30);
  if (months < 12) return `${months}${units.mo}`;
  return `${Math.floor(days / 365)}${units.y}`;
};

/**
 * Formats a Unix timestamp into a specified date format.
 * @param {number} time - Unix timestamp.
 * @param {string} [dateFormat='MMM d, yyyy'] - Desired date format.
 * @returns {string} Formatted date string.
 */
export const dateFormat = (time, df = 'MMM d, yyyy') => {
  const unixTime = fromUnixTime(time);
  return formatInLocale(unixTime, df);
};

/**
 * Converts a detailed time description into a shorter format, optionally appending 'ago'.
 * @param {string} time - Detailed time description (e.g., 'a minute ago').
 * @param {boolean} [withAgo=false] - Whether to append 'ago' to the result.
 * @returns {string} Shortened time description.
 */
export const shortTimestamp = (time, withAgo = false) => {
  // This function takes a time string and converts it to a short time string
  // with the following format: 1m, 1h, 1d, 1mo, 1y
  // The function also takes an optional boolean parameter withAgo
  // which will add the word "ago" to the end of the time string
  const suffix = withAgo ? ' ago' : '';
  const timeMappings = {
    'less than a minute ago': 'now',
    'in less than a minute': 'now',
    'a minute ago': `1m${suffix}`,
    'an hour ago': `1h${suffix}`,
    'a day ago': `1d${suffix}`,
    'a month ago': `1mo${suffix}`,
    'a year ago': `1y${suffix}`,
  };
  // Check if the time string is one of the specific cases
  if (timeMappings[time]) {
    return timeMappings[time];
  }
  const convertToShortTime = time
    .replace(/about|over|almost|/g, '')
    .replace(' minute ago', `m${suffix}`)
    .replace(' minutes ago', `m${suffix}`)
    .replace(' hour ago', `h${suffix}`)
    .replace(' hours ago', `h${suffix}`)
    .replace(' day ago', `d${suffix}`)
    .replace(' days ago', `d${suffix}`)
    .replace(' month ago', `mo${suffix}`)
    .replace(' months ago', `mo${suffix}`)
    .replace(' year ago', `y${suffix}`)
    .replace(' years ago', `y${suffix}`);
  return convertToShortTime;
};

/**
 * Formats a duration in seconds into mm:ss or hh:mm:ss.
 * @param {number|string} durationInSeconds - Duration in seconds.
 * @returns {string} Formatted duration string. Empty string for invalid input.
 */
export const formatDuration = durationInSeconds => {
  if (durationInSeconds === null || durationInSeconds === undefined) return '';

  const totalSeconds = Number(durationInSeconds);
  if (Number.isNaN(totalSeconds) || totalSeconds < 0) return '';

  const hours = Math.floor(totalSeconds / 3600);
  const minutes = Math.floor((totalSeconds % 3600) / 60);
  const seconds = totalSeconds % 60;

  const mm = minutes.toString().padStart(2, '0');
  const ss = seconds.toString().padStart(2, '0');
  if (hours > 0) {
    return `${hours.toString().padStart(2, '0')}:${mm}:${ss}`;
  }
  return `${mm}:${ss}`;
};

/**
 * Calculates the difference in days between now and a given timestamp.
 * @param {Date} now - Current date/time.
 * @param {number} timestampInSeconds - Unix timestamp in seconds.
 * @returns {number} Number of days difference.
 */
export const getDayDifferenceFromNow = (now, timestampInSeconds) => {
  const date = new Date(timestampInSeconds * 1000);
  return differenceInDays(now, date);
};

/**
 * Checks if more than 24 hours have passed since a given timestamp.
 * Useful for determining if retry/refresh actions should be disabled.
 * @param {number} timestamp - Unix timestamp.
 * @returns {boolean} True if more than 24 hours have passed.
 */
export const hasOneDayPassed = timestamp => {
  if (!timestamp) return true; // Defensive check
  return getDayDifferenceFromNow(new Date(), timestamp) >= 1;
};
