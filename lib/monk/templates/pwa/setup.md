## pwa

The app can be installed: on a phone's Home Screen, or as a desktop app
from the browser's address bar. On iOS, web push (monk add push) only
reaches an app installed this way. Nothing to start: the files are in
`public/`, and `config/pwa.rb` checks them at boot.

### Make it yours

- `public/manifest.webmanifest`: `name` (on the install prompt and the
  splash screen) and `short_name` (under the icon) start as `{{app}}`; set
  the name people should see. `theme_color` colours the title bar and the
  `theme-color` meta, `background_color` the splash screen.
- `public/icons/`: placeholders. Replace each with an image of the same
  size: `icon-192.png`, `icon-512.png`, `icon-maskable-512.png` (its
  content inside the middle 80%, since Android crops it to a circle or a
  rounded square) and `apple-touch-icon.png` (180×180, iOS).

### Helping people install

Add `<%= monk_install %>` to `app/views/layouts/app.erb` (or a page): a
banner, hidden until it applies, inviting people to install the app. On
iOS its button shows how to Add to Home Screen; on Android it opens
Chrome's prompt. It has no styles: style its `monk-install` classes.

On Android only Chrome and Samsung Internet install the app for real
(with notifications); Brave, DuckDuckGo, Firefox and a chat app's
built-in browser don't. Add `<%= monk_open_in_browser %>` to the pages a
shared link lands on, before sign-in: the sign-in form (above the email
field, so people switch before asking for a link) and an invitation. It
stays hidden in Chrome, and elsewhere offers to open the same page in
Chrome (Safari, from an iPhone app's built-in browser), with Copy link and
Not now. Never put it on a page whose URL works only once. It has no
styles either; a start:

```css
.monk-open-browser { display: grid; gap: .5rem; padding: 1rem; border: 1px solid; border-radius: .5rem; }
.monk-open-browser[hidden], .monk-open-browser [hidden] { display: none; }
.monk-open-browser__button { font-weight: bold; }
```

### Offline

Add `<%= monk_offline %>` to `app/views/layouts/app.erb`: a banner,
hidden until the page is offline, saying why. Style its `monk-offline`
classes, and the page with `[data-monk-offline]`. `public/offline.html`
is what the installed app shows when a page can't load: put your look
and words in it, keeping it self-contained.

### Before production

Service workers need https (or localhost): a phone opening the dev server
at `http://192.168.x.x` gets none. To try installing on a phone before
deploying, expose the dev server through an https tunnel.

### Check it works

1. `bundle exec rake test` runs `test/pwa_test.rb`: the manifest, its
   icons and `sw.js` are served, and pages link them.
2. By hand, in Chrome: open http://localhost:9292, then DevTools ›
   Application › Manifest lists no errors, and Service workers shows
   `/sw.js` activated. The address bar offers to install the app.
