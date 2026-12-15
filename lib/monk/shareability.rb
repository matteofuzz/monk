require_relative "errors"

module Monk
  # What to write instead, for the Ractor errors an app's code runs into.
  # Ruby says what failed; this adds a "Fix:" line for the causes it
  # reports, matched on its messages (the same on Ruby 4.0 and 4.1,
  # docs/plan-0-35.md, item 2). A message it doesn't recognize is left as
  # it is.
  module Shareability
    # [pattern, fix]: the fix is a format String, given the pattern's
    # first capture (a variable or constant name), if any.
    FIXES = Ractor.make_shareable([
      [/Proc's self is not shareable/,
       "define the block in a class or module body (inside `class App ... end`), not at the top level " \
       "of a file or inside a method: there `self` is an object worker Ractors can't share.",],
      [/can refer unshareable object .* from variable '([^']+)'/,
       "`%s` holds a mutable value. Make it a constant built with Ractor.make_shareable(...) and read " \
       "that, or build the value inside the block.",],
      [/accesses outer variables \(([^)]+)\)/,
       "the block changes `%s`, a local variable outside it, and a block run by worker Ractors can't. " \
       "Keep state that changes in a Monk::StateRactor or the database.",],
      [/outer variable '([^']+)' may be reassigned/,
       "`%s` is assigned again after the block. Assign it once, or use a constant.",],
      [/non-shareable objects in constant (\S+?)(?: by| of)/,
       "`%s` isn't shareable. Define it with Ractor.make_shareable(...) where it's defined: `.freeze` " \
       "alone leaves the strings inside it mutable.",],
    ])

    class << self
      # The Fix line for a Ruby error message, or nil.
      def fix(message)
        FIXES.each do |pattern, fix|
          match = pattern.match(message.to_s) or next
          return fix.include?("%s") ? format(fix, match[1]) : fix
        end
        nil
      end

      # The message, with its Fix line if there is one.
      def explain(message)
        fix = fix(message)
        fix ? "#{message}\nFix: #{fix}" : message.to_s
      end

      # The block made shareable, or `error` raised: "<what> is not
      # Ractor-shareable: <Ruby's message>", then the Fix line.
      def shareable!(block, what, error: UnshareableBlockError)
        Ractor.make_shareable(block)
      rescue ArgumentError, Ractor::IsolationError => e
        raise error, explain("#{what} is not Ractor-shareable: #{e.message}")
      end
    end
  end
end
