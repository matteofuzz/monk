# Logging in by email link or code (monk add auth). Monk::Auth makes and checks the
# tokens and sessions; these routes are the app's own, because they carry
# its decisions: the rate limit, where to go after logging in, JSON or HTML.
#
# monk:example auth-routes -- log in by email link or code, log out, a page for logged-in users.
# # Before going live: keep the rate limit (without one, anyone can make this
# # app send mail to any address), and list your redirects in config/auth.rb.
# class App
#   get("/login") { @title = "Log in"; render "auth/login" }
#
#   # The form in app/views/auth/login.erb; a failed submit renders it
#   # again with the error and its status. Once sent, the page asks for
#   # the code from the email ("Send a new code" posts here again).
#   post("/auth/request") do
#     @title = "Log in"
#     email = params[:email].to_s.strip.downcase
#     if email.empty?
#       @error = "Enter your email."
#       halt(422, render("auth/login"))
#     end
#     # One link per address per login_request_interval (config/auth.rb),
#     # counted in the database, so across every bin/server process.
#     unless Monk::Auth.allow_login_request?(email)
#       @error = "A link was just sent to this address: check your email, or try again in a minute."
#       halt(429, render("auth/login"))
#     end
#
#     # Sent here, in the request. With jobs, replace these lines with
#     # Monk::Auth::SendLoginLink.enqueue(email): the token is then made and
#     # sent in bin/jobs, and never stored.
#     login = Monk::Auth.request_login(email)
#     Monk::Auth.deliver_link(
#       email: email, link: Monk::Auth.login_link(login[:token]), token: login[:token], code: login[:code],
#     )
#     @email = email
#     render "auth/login"
#   end
#
#   # The code from the email, typed on the page that asked for it: works
#   # where the link wouldn't, like the installed app on an iPhone or a
#   # chat app's built-in browser.
#   post("/auth/code") do
#     @title = "Log in"
#     @email = params[:email].to_s.strip.downcase
#     session = Monk::Auth.redeem_code(@email, params[:code].to_s.strip)
#     unless session
#       @error = "That code is wrong or has expired."
#       halt(422, render("auth/login"))
#     end
#     set_session_cookie(session)
#     redirect(session[:redirect_to] || "/")
#   end
#
#   # The link in the email: callback_path in config/auth.rb.
#   get("/auth/callback/:token") do
#     session = Monk::Auth.redeem(params[:token])
#     # Back to the login page, where a new link or code can be asked for.
#     redirect("/login", flash: "This link has expired or was already used.") unless session
#     set_session_cookie(session)
#     redirect(session[:redirect_to] || "/")
#   end
#
#   # From a page, a form with the CSRF token:
#   #   <form method="post" action="/auth/logout"><%= csrf_field %><button>Log out</button></form>
#   post("/auth/logout") do
#     require_csrf!
#     log_out!
#     redirect "/login", flash: "You're logged out."
#   end
#
#   # The installed app on an iPhone starts with Safari's session (Add to
#   # Home Screen copies the cookies): register.js asks here once, on its
#   # first launch, for a session of its own (monk_head names this path,
#   # Monk::Auth::OWN_PATH), so logging out in one doesn't end the other.
#   post("/auth/own") do
#     require_csrf!
#     own_session! || halt(401)
#     json(ok: true)
#   end
#
#   get("/me") { json(email: require_user!) }
# end
# monk:end
