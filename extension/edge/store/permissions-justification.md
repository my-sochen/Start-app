# Permission justification for the store review (draft)

- nativeMessaging: the only channel to the CTW Launcher desktop app on the same computer (a small helper the CTW Launcher installer registers for the current user). No network server is involved.
- tabs: reads the address and title of open tabs only when the user asks CTW Launcher to capture open tabs.
- host access (all sites): when the user syncs, the extension fetches the page of each site the user saved in CTW Launcher, to read its title, short site name and icon. It never reads pages the user did not save, never injects scripts into pages, and never changes pages. Without all-sites access this lookup cannot work for arbitrary saved sites.
- favicon: reads the browser's own stored icon of a saved site as a fallback.

No remote code. No analytics. No data leaves the computer.
