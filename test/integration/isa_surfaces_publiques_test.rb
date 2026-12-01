require "test_helper"

# ISC-41 / #1312 — la liste close des surfaces publiques est LUE DANS L'ISA et
# confrontée à la table de routage, dans les deux sens.
#
# Pourquoi ce test existe. `public_routes_lint_test` (ISC-319) prouve déjà qu'aucune
# route ne répond hors de la pile d'authentification sans être déclarée — mais elle
# est déclarée DANS LE TEST. L'ISA, elle, était crue sur parole : le webhook des
# chatbots (#49) et l'écran d'accueil (#1045) étaient déclarés dans le lint et
# absents de la liste close de ISC-41, et l'énoncé de tête de l'ISA disait encore
# « aucune page publique dans Terranova » trois mois après que le produit l'ait
# réfuté. Une description qu'aucune probe ne touche dérive ; celle-ci la touche.
#
# Ce test ne remplace pas le lint comportemental, il le complète : le lint dit
# « rien de public n'est indéclaré », celui-ci dit « ce que l'ISA déclare est
# exactement ce que le routeur sert ».
class IsaSurfacesPubliquesTest < ActiveSupport::TestCase
  ISA = Rails.root.join("docs/surfaces-publiques.md")

  # Contrôleurs qui ouvrent un accès non authentifié SANS être une surface
  # publique de produit : la porte d'entrée elle-même et la plomberie. Ils n'ont
  # rien à faire dans la liste close de ISC-41 — leur déclaration, avec sa
  # raison, vit dans `public_routes_lint_test`.
  HORS_LISTE = {
    "SessionsController"  => "porte d'entrée (new/create) — on ne se connecte pas depuis une session",
    "PasswordsController" => "réinitialisation par email (jeton signé) — même porte",
    "LoginCodesController" => "connexion sans mot de passe (ISC-1554) — lien et code par email, même porte",
    "MemberEmailConfirmationsController" => "confirmation d'une adresse secondaire (2026-10-21) — jeton signé par email, même porte",
    "NativeController"    => "path_configuration Hotwire Native : constante statique, aucune donnée"
  }.freeze

  # Le portail membre est déclaré par HÔTE (`my.semisto.org`) et non par chemin :
  # ses dizaines de routes vivent sur un hôte dédié derrière une session Member.
  # Lister ses chemins un à un n'apporterait rien ; on exige que l'hôte soit nommé.
  HOTE_PORTAIL_MEMBRE = "my.semisto.org".freeze

  setup do
    @ligne_isc41 = File.readlines(ISA, encoding: "UTF-8").find { |l| l.start_with?("- [x] ISC-41:") }
    assert @ligne_isc41, "ISC-41 introuvable dans docs/surfaces-publiques.md — la liste close est la source de ce test"
    @declarees = @ligne_isc41.scan(/`(\/[^`]+)`/).flatten.uniq
    assert_operator @declarees.size, :>=, 5, "liste close suspecte : #{@declarees.inspect}"
  end

  test "chaque chemin de la liste close de ISC-41 est encore servi par le routeur" do
    fantomes = @declarees.reject { |chemin| chemins_servis.any? { |servi| couvre?(chemin, servi) } }

    assert_empty fantomes, <<~MSG
      #{fantomes.size} entrée(s) de la liste close de ISC-41 ne correspondent à AUCUNE route servie.
      Une surface retirée du produit doit sortir de la liste (ou y rester avec la mention de sa
      date de retrait) — sinon l'ISA décrit un produit qui n'existe plus :
      #{fantomes.join("\n")}
    MSG
  end

  test "chaque route du namespace public/ figure dans la liste close de ISC-41" do
    servies = routes_par_controleur.filter_map { |c, chemins| chemins if c.start_with?("public/") }.flatten.uniq
    assert_operator servies.size, :>, 3, "le namespace public/ semble vide (#{servies.size} routes)"

    indeclarees = servies.reject { |servi| @declarees.any? { |chemin| couvre?(chemin, servi) } }

    assert_empty indeclarees, <<~MSG
      #{indeclarees.size} route(s) du namespace public/ sont servies sans figurer dans la liste
      close de ISC-41 (ISA.md). Une surface publique non déclarée est un défaut : déclare-la dans
      ISC-41 avec sa raison, ou retire la route.
      #{indeclarees.join("\n")}
    MSG
  end

  test "chaque contrôleur qui ouvre un accès non authentifié est déclaré dans ISC-41" do
    manquants = controleurs_non_authentifies.filter_map do |klass|
      next if HORS_LISTE.key?(klass.name)
      chemins = chemins_du_controleur(klass)
      next if chemins.any? { |servi| @declarees.any? { |chemin| couvre?(chemin, servi) } }
      next if klass.name.start_with?("MySemisto::") && @ligne_isc41.include?(HOTE_PORTAIL_MEMBRE)
      "#{klass.name} → #{chemins.first(4).join(', ')}"
    end

    assert_empty manquants, <<~MSG
      #{manquants.size} contrôleur(s) ouvrent un accès non authentifié (`allow_unauthenticated_access`
      ou héritage direct d'ActionController::Base) sans qu'aucun de leurs chemins figure dans la
      liste close de ISC-41 (ISA.md), et sans être déclarés hors-liste ici avec leur raison.
      Ce n'est pas une coquille de documentation : c'est une surface publique dont l'ISA ne parle pas.
      #{manquants.join("\n")}
    MSG
  end

  private

  # Un chemin déclaré COUVRE une route servie s'il en est le préfixe :
  # `/registration/:token` couvre `/registration/:token/thanks`, et `/pay/:token`
  # couvre `/pay/:token/checkout` — c'est bien la même surface.
  def couvre?(declare, servi)
    servi == declare || servi.start_with?("#{declare}/")
  end

  def chemins_servis
    @chemins_servis ||= routes_par_controleur.values.flatten.uniq
  end

  def routes_par_controleur
    @routes_par_controleur ||= Rails.application.routes.routes.each_with_object({}) do |route, acc|
      controleur = route.defaults[:controller]
      next if controleur.blank?
      (acc[controleur] ||= []) << route.path.spec.to_s.sub("(.:format)", "")
    end.transform_values(&:uniq)
  end

  def chemins_du_controleur(klass)
    routes_par_controleur.filter_map do |controleur, chemins|
      chemins if classe_du_controleur(controleur)&.<=(klass)
    end.flatten.uniq
  end

  def classe_du_controleur(controleur)
    "#{controleur.camelize}Controller".constantize
  rescue NameError
    nil
  end

  # Détection par la SOURCE, pas par introspection de callbacks : `skip_before_action`
  # conditionnel ne s'inspecte pas de façon stable d'une version de Rails à l'autre,
  # alors que les deux gestes qui ouvrent une porte se lisent en clair dans le fichier.
  def controleurs_non_authentifies
    @controleurs_non_authentifies ||= begin
      Rails.application.eager_load!
      racine = Rails.root.join("app/controllers")
      Dir.glob(racine.join("**/*.rb")).filter_map do |fichier|
        source = File.read(fichier, encoding: "UTF-8")
        next unless source.match?(/^\s*allow_unauthenticated_access\b/) ||
                    source.match?(/^\s*class \w+ < ActionController::Base\b/)
        nom = Pathname.new(fichier).relative_path_from(racine).to_s.delete_suffix(".rb").camelize
        klass = nom.safe_constantize
        next if klass.nil? || klass == ApplicationController # la base authentifiée elle-même
        klass
      end
    end
  end
end
