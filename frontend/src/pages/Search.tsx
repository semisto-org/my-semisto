// `/search` is a deep link, not a page. The team shell sees this path and
// opens the spotlight over whatever is behind it (see `SpotlightSearch`).
// Closing the overlay leaves the address for the home screen.
export function Search() {
  return null;
}
