/**
 * The app on the App Store, the main way into the journey. Set
 * NEXT_PUBLIC_APP_STORE_URL to send people somewhere else (a campaign link,
 * say); otherwise it's the listing itself.
 */
export const APP_STORE_ID = "6839505688";
export const APP_STORE_URL =
  process.env.NEXT_PUBLIC_APP_STORE_URL || `https://apps.apple.com/app/30-days-on-the-mount/id${APP_STORE_ID}`;
