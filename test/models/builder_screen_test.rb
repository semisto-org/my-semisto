require "test_helper"

# ISC-1142 (#1182) — chaque écran a un nom, en français.
#
# Le banc qui compte ici est le DERNIER : il itère toutes les routes GET de
# l'application et exige un nom pour chacune. C'est une porte, pas une
# vérification — un contrôleur neuf sans entrée i18n fait rougir la suite le
# jour où il naît, au moment où l'ajouter coûte trente secondes, plutôt que six
# mois plus tard sur la fiche d'une demande où l'on lira « Terranova » sans
# savoir de quoi il s'agissait.
class BuilderScreenTest < ActiveSupport::TestCase
  test "l'action se replie derrière le nom du contrôleur" do
    assert_equal "Tâches › fiche", BuilderScreen.label("todos#show")
    assert_equal "Tâches › liste", BuilderScreen.label("todos#index")
    assert_equal "Projets › création", BuilderScreen.label("projects#new")
    assert_equal "Projets › création", BuilderScreen.label("projects#create")
    assert_equal "Projets › édition", BuilderScreen.label("projects#edit")
    assert_equal "Projets › édition", BuilderScreen.label("projects#update")
  end

  test "le namespace se lit comme un chemin de lecture, pas comme du code" do
    assert_equal "Academy › Activités › liste", BuilderScreen.label("academio/activities#index")
    assert_equal "Administratif › Dépenses › fiche", BuilderScreen.label("administratio/expenses#show")
    assert_equal "Base de données végétale › Espèces › fiche", BuilderScreen.label("planto/species#show")
    assert_equal "Design Labs Dashboard › Projets de design › liste", BuilderScreen.label("conceptio/designs#index")
    assert_equal "Terranova Builder › création", BuilderScreen.label("builder/requests#new")
  end

  test "une action hors des six REST n'ajoute rien plutôt que d'inventer un mot" do
    assert_equal "Projets", BuilderScreen.label("projects#archive")
  end

  test "un contrôleur inconnu se replie sur « My Semisto » — l'écran ne casse pas" do
    assert_equal "My Semisto", BuilderScreen.label("licornes/roses#index")
    assert_equal "My Semisto", BuilderScreen.label("")
    assert_equal "My Semisto", BuilderScreen.label(nil)
  end

  test "une demande née dans la lentille se reconnaît" do
    assert BuilderScreen.depuis_la_lentille?("builder/requests#new")
    assert BuilderScreen.depuis_la_lentille?("builder/requests#index")
    assert_not BuilderScreen.depuis_la_lentille?("todos#show")
    assert_not BuilderScreen.depuis_la_lentille?(nil)
  end

  test "une URL archivée retrouve sa route, et une URL inconnue ne fait pas tomber" do
    assert_equal "projects/people#show", BuilderScreen.route_for_path("/projects/13/people")
    assert_nil BuilderScreen.route_for_path("/cette/page/na/jamais/existe")
    assert_nil BuilderScreen.route_for_path("")
  end

  # ── LA PORTE ────────────────────────────────────────────────────────────────
  #
  # `rails/*` et `turbo/*` sont exclus : ce sont des points d'entrée du
  # framework (le manifeste PWA, le service worker, la configuration de
  # navigation native), pas des écrans. Personne n'est jamais « sur » le
  # `manifest.json` au moment où il bute sur quelque chose.
  NAMESPACES_HORS_ECRAN = %w[rails/ turbo/].freeze

  test "CHAQUE route GET de l'application a un nom d'écran en français" do
    sans_nom = []
    techniques = []

    routes_d_ecran.each do |controleur, action|
      base = BuilderScreen.libelle_du_controleur(controleur)
      if base.blank?
        sans_nom << controleur
        next
      end

      libelle = BuilderScreen.label("#{controleur}##{action}")
      # « Non technique » se MESURE, sinon la règle ne vaut rien — mais elle se
      # mesure sur la FORME, pas sur le vocabulaire. Trois interdits, et chacun
      # attrape une façon distincte de recopier du code dans une interface :
      #   `#`  — la syntaxe de route (`todos#show`) ;
      #   `/`  — le namespace du contrôleur (`academio/activities`) ;
      #   `_`  — le snake_case, qui n'existe que dans le code.
      #
      # Ce qu'on NE bannit PAS : un libellé qui ressemble au nom du contrôleur.
      # « Notifications », « Participants », « Palettes », « Pings » sont le mot
      # français juste ET l'orthographe du code ; exiger un synonyme là où le
      # mot existe déjà ferait écrire plus mal, pas plus clair. Ce qui garantit
      # qu'un libellé a été PENSÉ, ce n'est pas cette liste — c'est
      # `sans_nom` : une entrée i18n écrite à la main, contrôleur par
      # contrôleur, sans repli automatique nulle part.
      coupable = libelle.blank? || libelle.match?(%r{[#/_]})
      techniques << "#{controleur}##{action} → #{libelle}" if coupable
    end

    assert_empty sans_nom.uniq,
                 "ces contrôleurs n'ont pas d'entrée `builder.screens` dans config/locales/fr.yml — " \
                 "ajoute-les, sinon leurs demandes s'afficheront « My Semisto »"
    assert_empty techniques, "ces libellés d'écran restent techniques"
  end

  test "la porte regarde bien toute l'application, pas trois routes" do
    assert_operator routes_d_ecran.size, :>, 300,
                    "si ce nombre s'effondre, c'est le FILTRE qui est cassé, pas l'application"
  end

  private

  # Les routes GET qui désignent un écran : hors API (pas d'humain derrière),
  # hors `/up` (la sonde de santé) et hors points d'entrée du framework.
  def routes_d_ecran
    @routes_d_ecran ||= Rails.application.routes.routes.filter_map do |route|
      next unless route.verb.to_s.include?("GET")

      chemin = route.path.spec.to_s
      next if chemin.start_with?("/api", "/rails", "/up")

      controleur = route.defaults[:controller].presence
      next if controleur.nil? || NAMESPACES_HORS_ECRAN.any? { |n| controleur.start_with?(n) }

      [ controleur, route.defaults[:action].to_s ]
    end.uniq
  end
end
