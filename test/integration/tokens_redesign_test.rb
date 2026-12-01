require "test_helper"

# Redesign My Semisto, PR 1 (2026-10-24) — les tokens que les PR suivantes
# consomment. Le test lit la feuille source : une PR qui retire un token dont
# une vue dépend rougit ici, avant que la vue ne tombe en silence sur la couleur
# par défaut du navigateur.
class TokensRedesignTest < ActiveSupport::TestCase
  FEUILLE = Rails.root.join("app/assets/tailwind/application.css")

  TOKENS = {
    "--color-link" => "var(--color-brand-600)",
    "--color-canvas" => "#f7f3ea",
    "--color-surface" => "#ffffff",
    "--color-line" => "#e6e0d6",
    "--color-control" => "#857b6e",
    "--color-espace" => "#2d6a4f",
    "--color-espace-tint" => "#e5f0ea",
    "--color-bar" => "#3c3956",
    "--color-bar-fg" => "#ffffff",
    "--color-bar-fg2" => "#dcdae6",
    "--color-pole-design-fill" => "#afbd00",
    "--color-pole-design-ink" => "#5c6600",
    "--color-pole-design-tint" => "#f1f3d6",
    "--color-pole-academy-tint" => "#f8e6e5",
    "--color-pole-nursery-ink" => "#8a5300",
    "--color-pole-nursery-tint" => "#fdf0d9",
    "--color-pole-heroes-tint" => "#e6edf4",
    "--color-ok-fg" => "#1f6b46", "--color-ok-bg" => "#e7f2ea",
    "--color-alerte-fg" => "#7a4f00", "--color-alerte-bg" => "#fbefd0",
    "--color-erreur-fg" => "#9d301f", "--color-erreur-bg" => "#fbe8e4",
    "--color-info-fg" => "#3c3956", "--color-info-bg" => "#efeef6",
    "--color-disabled-fg" => "#8e8477", "--color-disabled-bg" => "#efebe4",
    "--duration-hover" => "200ms",
    "--radius-md" => "8px"
  }.freeze

  setup { @css = File.read(FEUILLE) }

  test "chaque token du redesign est posé avec sa valeur" do
    TOKENS.each do |nom, valeur|
      assert_match(/^\s*#{Regexp.escape(nom)}:\s*#{Regexp.escape(valeur)};/, @css, "#{nom} doit valoir #{valeur}")
    end
  end

  test "le lien n'est plus le bleu Basecamp" do
    refute_match(/--color-link:\s*#2377d2/i, @css)
  end

  test "la serif du grand titre est déclarée et auto-hébergée" do
    assert_match(/--font-display:\s*"EB Garamond"/, @css)
    police = Rails.root.join("app/assets/stylesheets/eb_garamond.css").read
    assert_match(/font-weight: 500/, police)
    refute_match(/font-style: italic/, police)
    assert Rails.root.join("app/assets/fonts/eb-garamond/eb-garamond-500.woff2").exist?
  end

  test "les champs ont un bord de contrôle lisible" do
    champs = @css[/\.input, \.input-sm, \.textarea, \.select, \.select-sm \{.*?\}/m]
    assert_includes champs, "border: 1.5px solid var(--color-control)"
  end

  # PR 5 — la My Bar à l'encre prune, focus blanc, libellés au large.
  test "la My Bar prend l'encre de la marque" do
    barre = @css[/^\.tn-my-bar \{\n  background-color.*?\}/m]
    assert barre, "la règle de fond de la My Bar a disparu"
    assert_includes barre, "var(--color-bar)"
    assert_match(/\.tn-my-bar :focus-visible \{\s*outline: 2px solid #fff;/, @css)
    assert_match(/@media \(width >= 90rem\) \{\s*\.tn-my-bar-libelle \{ display: inline; \}/, @css)
  end
end
