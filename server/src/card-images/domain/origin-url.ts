export function isAllowedCardImageOrigin(value: string): boolean {
  const url = URL.parse(value);

  return (
    url != null &&
    url.protocol === 'https:' &&
    url.hostname === 'images.scrydex.com' &&
    url.port === '' &&
    url.username === '' &&
    url.password === ''
  );
}
