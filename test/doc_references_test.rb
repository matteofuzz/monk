require_relative "test_helper"

# A scaffolded app's AGENTS.md sends its agent to Monk's docs inside the
# installed gem. Every docs/... file a template names must be one the gem
# ships, or the agent finds nothing and falls back on guessing.
class DocReferencesTest < Minitest::Test
  ROOT = File.expand_path("..", __dir__)

  def test_every_doc_a_template_names_ships_in_the_gem
    shipped = Gem::Specification.load(File.join(ROOT, "monkrb.gemspec")).files
    missing = []
    Dir[File.join(ROOT, "lib/monk/templates/**/*")].each do |path|
      next unless File.file?(path)

      File.binread(path).scan(%r{docs/[\w./-]+\.md}n).uniq.each do |doc|
        missing << "#{path.delete_prefix("#{ROOT}/")}: #{doc}" unless shipped.include?(doc)
      end
    end
    assert_empty missing, "templates name docs the gem doesn't ship"
  end

  def test_the_gem_ships_the_guides_but_not_the_history
    shipped = Gem::Specification.load(File.join(ROOT, "monkrb.gemspec")).files

    assert_includes shipped, "docs/guides/auth.md"
    assert_includes shipped, "docs/design/ractor.md"
    assert(shipped.none? { |file| file.start_with?("docs/history/") })
  end
end
