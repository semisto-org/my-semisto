require "test_helper"

# Probe de complétude des liens profonds (Basecamp art. 1162 — chaque ligne d'une
# liste mène à SON élément).
#
# Le repli « lien vers le projet » marche toujours : un type oublié ne casse rien,
# il envoie juste au mauvais endroit. C'est ce qui rendait l'oubli invisible — la
# table était restée à six entrées quand vingt-deux outils avaient déjà leur page,
# et l'événement (`ScheduleEntry`) y manquait le lendemain de la livraison de sa
# page.
#
# La probe lit les ROUTES, pas une liste : « ce type a-t-il une page GET dédiée ? »
# est une question à laquelle le routeur répond. La première version demandait
# seulement si un helper `<type>_path` existait — ce qui est vrai aussi quand la
# route n'est qu'un PATCH/DELETE, et m'a fait déclarer `Todolist` liée en
# profondeur alors qu'elle n'a pas de page. Un test existant l'a refusé.
class DeepLinkCompletenessTest < ActionDispatch::IntegrationTest
  # Rails 8 charge les routes à la demande en test : `named_routes` reste vide
  # tant que rien ne les a tirées, et le test qui la lit en premier (selon la
  # graine) voyait zéro route. On les charge avant chaque test.
  setup { Rails.application.reload_routes_unless_loaded }

  # Contrôleurs qui servent un `GET …/:id` en action `show`.
  def show_controllers
    @show_controllers ||= Rails.application.routes.routes.filter_map do |r|
      next unless r.verb == "GET" && r.defaults[:action] == "show"
      next unless r.path.spec.to_s.end_with?("/:id(.:format)")
      r.defaults[:controller]
    end.to_set
  end

  # Un recordable a une page dédiée quand son contrôleur homonyme sert ce GET.
  #
  # ISC-1136 — l'heuristique par NOM DE CONTRÔLEUR ne voit pas une page rangée
  # sous une lentille (`Builder::RequestsController` sert bien `GET
  # /builder/requests/:id`, mais s'appelle « builder/requests »). Elle reste
  # l'outil de DÉTECTION (« un type a une page et personne ne l'a déclaré »),
  # tandis que la vérification inverse — « ce lien profond mène-t-il vraiment
  # quelque part ? » — se lit désormais sur la ROUTE du helper déclaré, ce qui
  # est plus vrai : c'est le routeur qui sait ce qu'une URL sert.
  def types_with_own_page
    Recording.recordable_types.select { |t| show_controllers.include?(t.underscore.pluralize) }
  end

  # La route nommée derrière un helper `…_path` sert-elle bien un `GET /…/:id`
  # en action `show` ?
  def page_dediee?(helper)
    route = Rails.application.routes.named_routes.get(helper.to_s.sub(/_path\z/, ""))
    return false unless route

    return false unless route.verb == "GET" && route.path.spec.to_s.end_with?("/:id(.:format)")

    # Une page passée dans l'application React : l'ancienne adresse redirige
    # vers elle (le Playbook, `/playbook/pages/:id` → `/app/playbook/pages/:id`).
    route.defaults[:action] == "show" || route.app.app.is_a?(ActionDispatch::Routing::Redirect)
  end

  test "tout recordable qui a une page dédiée est lié en profondeur" do
    manquants = types_with_own_page - EverythingHelper::DEEP_LINKED_TYPES.keys

    assert_empty manquants,
      "ces types ont une page GET dédiée mais l'activité, Everything et Hey! renvoient " \
      "vers leur projet : #{manquants.join(', ')}. Ajoute-les à DEEP_LINKED_TYPES."
  end

  test "aucun lien profond ne pointe vers une page qui n'existe pas" do
    fantomes = EverythingHelper::DEEP_LINKED_TYPES.reject { |_type, helper| page_dediee?(helper) }.keys

    assert_empty fantomes,
      "ces types sont déclarés liés en profondeur mais n'ont pas de `GET /…/:id` : " \
      "#{fantomes.join(', ')}. Une route PATCH suffit à créer le helper `<type>_path` — " \
      "l'existence du helper ne prouve pas qu'il y ait une page."
  end

  test "tout recordable est classé : lié en profondeur, ou déclaré ne pas l'être" do
    classes = EverythingHelper::DEEP_LINKED_TYPES.keys + EverythingHelper::NOT_DEEP_LINKED.keys
    orphelins = Recording.recordable_types - classes

    assert_empty orphelins,
      "recordables non classés : #{orphelins.join(', ')} — livrer un outil oblige à dire " \
      "s'il a une page, et à écrire pourquoi quand il n'en a pas."

    fantomes = classes - Recording.recordable_types
    assert_empty fantomes, "types listés mais inexistants : #{fantomes.join(', ')}"
  end

  test "chaque lien profond pointe sur un helper de route qui existe" do
    manquants = EverythingHelper::DEEP_LINKED_TYPES.reject do |_type, helper|
      Rails.application.routes.url_helpers.respond_to?(helper)
    end

    assert_empty manquants.keys,
      "helpers de route absents : #{manquants.map { |t, h| "#{t}→#{h}" }.join(', ')}"
  end
end
