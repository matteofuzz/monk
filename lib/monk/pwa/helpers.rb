module Monk
  module Pwa
    # Mixed into Monk::Context when "monk/pwa" is required, before Boot.
    module Helpers
      # For the layout's <%= monk_head %>: the manifest, the theme colour,
      # the Home Screen icon iOS uses, Monk's script that registers /sw.js,
      # and its offline client. Nothing until config/pwa.rb has called Monk::Pwa.configure.
      #
      # The manifest and the service worker are linked by their plain
      # paths, never asset_path's ?v=: a service worker's URL is its
      # identity, so a new one each deploy would be a new registration.
      def head_tags
        return super unless Monk::Pwa.configured?

        theme_color = Monk::Pwa.manifest["theme_color"]
        super + [
          %(<link rel="manifest" href="#{h(Pwa::MANIFEST_PATH)}">),
          (%(<meta name="theme-color" content="#{h(theme_color)}">) if theme_color.is_a?(String)),
          %(<link rel="apple-touch-icon" href="#{h(asset_path(Monk::Pwa.apple_touch_icon))}">),
          %(<script type="module" src="#{h(asset_path("#{Pwa::CLIENT_PATH}/register.js"))}"></script>),
          %(<script type="module" src="#{h(asset_path("#{Pwa::CLIENT_PATH}/offline.js"))}"></script>),
        ].compact
      end

      # iOS's own Share and Add to Home Screen glyphs, for the sheet's
      # steps; currentColor, so they take the app's text colour.
      SHARE_ICON = '<svg class="monk-install__icon" viewBox="0 0 24 24" width="20" height="20" aria-hidden="true" ' \
                   'fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" ' \
                   'stroke-linejoin="round">' \
                   '<path d="M12 3v12M7.5 7.5 12 3l4.5 4.5"/><path d="M8 10H6v11h12V10h-2"/></svg>'.freeze
      ADD_ICON = '<svg class="monk-install__icon" viewBox="0 0 24 24" width="20" height="20" aria-hidden="true" ' \
                 'fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round">' \
                 '<rect x="3.5" y="3.5" width="17" height="17" rx="4"/><path d="M12 8v8M8 12h8"/></svg>'.freeze

      # monk_install's line, outside Safari, for an install that may not
      # bring the session along.
      SIGNIN_ELSEWHERE = "Then open it from your Home Screen, and sign in there with a code if it asks.".freeze

      # A banner inviting people to install the app, for a layout or a page:
      #   <%= monk_install %>
      # Hidden until register.js shows it: on iOS, where its button opens
      # a sheet saying how to Add to Home Screen, or once the browser
      # offered its own prompt (Android's Chrome), which the button opens;
      # never in the installed app, nor on a desktop, nor where
      # monk_open_in_browser offers another browser. The sheet's Share
      # step is worded for the iOS browser (data-pwa-browser): Safari's
      # bar, Chrome's address bar, or the menu (Firefox, Edge, DuckDuckGo).
      # Outside Safari it also says to sign in inside the app if it asks,
      # since an install there may not bring the session along
      # (signin_elsewhere: nil leaves the line out). BEM classes and no
      # styles: the app styles it. Every text can be overridden (another
      # language, say); the app's name is the manifest's.
      def monk_install(text: nil, button: "Install", share: "Tap Share", share_chrome: "Tap Share in the address bar",
                       share_menu: "Open the menu, then Share", add: "then Add to Home Screen",
                       signin_elsewhere: SIGNIN_ELSEWHERE, close: "OK")
        return raw("") unless Monk::Pwa.configured?

        text ||= "Install #{Monk::Pwa.manifest["name"]} on your device."
        shares = { "safari" => share, "chrome" => share_chrome, "menu" => share_menu }.map do |browser, label|
          attributes = %(data-monk-install-share="#{browser}"#{" hidden" unless browser == "safari"})
          %(      <li class="monk-install__step" #{attributes}>#{h(label)} #{SHARE_ICON}</li>)
        end
        signin = signin_elsewhere &&
                 %(\n      <li class="monk-install__step" data-monk-install-signin hidden>#{h(signin_elsewhere)}</li>)
        raw(<<~HTML.chomp)
          <div class="monk-install" data-monk-install-banner hidden>
            <p class="monk-install__text">#{h(text)}</p>
            <button type="button" class="monk-install__button" data-monk-install>#{h(button)}</button>
            <dialog class="monk-install__sheet" data-monk-install-sheet>
              <ol class="monk-install__steps">
          #{shares.join("\n")}
                <li class="monk-install__step">#{h(add)} #{ADD_ICON}</li>#{signin}
              </ol>
              <form method="dialog"><button class="monk-install__close">#{h(close)}</button></form>
            </dialog>
          </div>
        HTML
      end

      # A banner offering another browser, one that installs the app, for
      # the pages a link lands on (sign-in, an invitation):
      #   <%= monk_open_in_browser %>
      # Hidden until register.js shows it, where data-pwa-elsewhere is set:
      # on Android anything but Chrome and Samsung Internet, on iOS a chat
      # app's built-in browser or Brave. It shows the text for the platform
      # and the reason, and a link opening the same page in Chrome
      # (Android) or Safari (iOS); Copy link, for a browser that ignores
      # it; on iOS the ••• line; and Not now, which hides it for 7 days.
      # The texts promise notifications only when Monk::Push is
      # configured. BEM classes and no styles: the app styles it. Every
      # text can be overridden (another language, say); the app's name is
      # the manifest's.
      def monk_open_in_browser(in_app: nil, no_push: nil, browser: nil, ios_in_app: nil, ios_browser: nil,
                               button: "Open in Chrome", ios_button: "Open in Safari", copy: "Copy link",
                               copied: "Copied", ios_hint: "Or tap ••• and choose Open in Safari.",
                               dismiss: "Not now")
        return raw("") unless Monk::Pwa.configured?

        texts = {
          "android-in-app" => in_app, "android-no-push" => no_push, "android-browser" => browser,
          "ios-in-app" => ios_in_app, "ios-browser" => ios_browser,
        }.to_h { |key, text| [key, text || open_in_browser_text(key)] }
        lines = texts.map do |key, text|
          %(  <p class="monk-open-browser__text" data-monk-open-browser-text="#{key}" hidden>#{h(text)}</p>)
        end
        raw(<<~HTML.chomp)
          <div class="monk-open-browser" data-monk-open-browser-banner hidden>
          #{lines.join("\n")}
            <a class="monk-open-browser__button" data-monk-open-browser="android" hidden>#{h(button)}</a>
            <a class="monk-open-browser__button" data-monk-open-browser="ios" hidden>#{h(ios_button)}</a>
            <button type="button" class="monk-open-browser__copy" data-monk-copy-link data-monk-copied="#{h(copied)}" hidden>#{h(copy)}</button>
            <p class="monk-open-browser__ios" data-monk-open-browser-ios hidden>#{h(ios_hint)}</p>
            <button type="button" class="monk-open-browser__dismiss" data-monk-open-browser-dismiss>#{h(dismiss)}</button>
          </div>
        HTML
      end

      # A banner saying the app is offline, and why, for a layout:
      #   <%= monk_offline %>
      # Hidden until offline.js shows it, with the text for the reason:
      # no network, the server not answering (a deploy, a crash), or no
      # answer at all. role="status", so screen readers announce it. BEM
      # classes and no styles: the app styles it, and <html
      # data-monk-offline> for the rest of the page. Every text can be
      # overridden (another language, say).
      def monk_offline(network: "You’re offline.", server: "Can’t reach the server, retrying…",
                       unreachable: "Can’t connect.")
        return raw("") unless Monk::Pwa.configured?

        texts = { "network" => network, "server" => server, "unreachable" => unreachable }.map do |reason, text|
          %(  <p class="monk-offline__text" data-monk-offline-reason="#{reason}" hidden>#{h(text)}</p>)
        end
        raw(%(<div class="monk-offline" data-monk-offline-banner role="status" hidden>\n#{texts.join("\n")}\n</div>))
      end

      private

      # monk_open_in_browser's default texts: with notifications only when
      # Monk::Push is configured; without them "no-push" says nothing a
      # browser without push lacks, so it reads as "browser".
      def open_in_browser_text(key)
        name = Monk::Pwa.manifest["name"]
        if Monk.const_defined?(:Push) && Monk::Push.configured?
          {
            "android-in-app" => "To install #{name} and get notifications, open it in Chrome.",
            "android-no-push" => "This browser can’t show #{name}’s notifications. Open it in Chrome to install it.",
            "android-browser" => "To install #{name} as an app with notifications, open it in Chrome.",
            "ios-in-app" => "To install #{name} and get notifications, open it in Safari.",
            "ios-browser" => "To install #{name} and get notifications, open it in Safari.",
          }
        else
          {
            "android-in-app" => "To install #{name}, open it in Chrome.",
            "android-no-push" => "To install #{name} as an app, open it in Chrome.",
            "android-browser" => "To install #{name} as an app, open it in Chrome.",
            "ios-in-app" => "To install #{name}, open it in Safari.",
            "ios-browser" => "To install #{name}, open it in Safari.",
          }
        end.fetch(key)
      end
    end
  end
end
