export function isAllowedCardImageOrigin(value: string): boolean {
  const url = URL.parse(value);

  return (
    url != null &&
    url.protocol === 'https:' &&
    ['images.scrydex.com', 'cards.tcggraph.io'].includes(url.hostname) &&
    url.port === '' &&
    url.username === '' &&
    url.password === ''
  );
}
