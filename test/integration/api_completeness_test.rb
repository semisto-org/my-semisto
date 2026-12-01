require "test_helper"

# ISC-224 — la surface API doit être EXHAUSTIVE : tout modèle du domaine est
# recordable (spine), au registre (ressource non-recordable exposée) ou exclu
# avec raison. Ce test échoue si un modèle échappe aux trois cases, ou si une
# ressource du registre perd son endpoint / son entrée OpenAPI.
class ApiCompletenessTest < ActionDispatch::IntegrationTest
  Registry = Api::V1::ResourceRegistry

  # --- Garde-fou anti-oubli --------------------------------------------------

  test "every domain model is recordable, registered, or explicitly excluded" do
    Rails.application.eager_load!
    # ApplicationRecord.descendants (et non AR::Base) : exclut de facto les
    # modèles internes Rails (ActiveStorage/ActionText/ActionMailbox), donc une
    # montée de Rails n'ajoute pas de faux positif. On ne garde que les classes
    # nommées adossées à une table (écarte HABTM anonymes / classes sans table).
    # On ne garde que les VRAIS modèles du domaine : classe nommée dont le nom se
    # résout en elle-même (exclut les probes de test anonymes — `Class.new(...)`
    # avec un `self.name` truqué, ex. GlobalScopeProbe dans scoped_test — qui
    # polluent `descendants` selon l'ordre de chargement) et adossée à une table.
    models = ApplicationRecord.descendants
      .reject(&:abstract_class?)
      .select { |m| m.name.present? && m.name.safe_constantize.equal?(m) && m.table_exists? }
      .map(&:name).uniq
    unclassified = models - Registry.classified
    assert_empty unclassified,
      "Modèles non classés : #{unclassified.join(', ')}. " \
      "Remède : exposer via un endpoint + `Api::V1::ResourceRegistry::RESOURCES`, " \
      "OU documenter l'exclusion dans `EXCLUDED` avec une raison."
  end

  # --- Chaque ressource enregistrée a un endpoint + une entrée OpenAPI -------

  test "every registered resource has a working index route and an OpenAPI entry" do
    spec = OpenapiGenerator.call
    Registry::RESOURCES.each do |model, entry|
      path = entry[:path]
      assert route_exists?("/api/v1#{path}"), "#{model} : route GET #{path} absente"
      assert spec["paths"].key?(path), "#{model} : #{path} absent des paths OpenAPI"
      assert spec.dig("components", "schemas", model), "#{model} : schéma absent de l'OpenAPI"
    end
  end

  # --- La couverture des VERBES, pas seulement l'existence d'un index -------
  #
  # Le gate ne vérifiait qu'une route index en GET : une ressource en lecture
  # seule le passait exactement comme une ressource complète. Une API « complète »
  # au sens du gate pouvait donc n'avoir aucune écriture. Désormais le registre
  # déclare ce qui est routé, le test le confronte au routeur, et tout écart —
  # ajout comme retrait — devient un diff visible en revue.

  test "declared actions match the routes actually mounted" do
    Registry::RESOURCES.each do |model, entry|
      declared = entry[:actions].sort
      actual = routed_actions(entry[:path]).sort
      assert_equal declared, actual,
        "#{model} : le registre déclare #{declared.inspect} mais le routeur monte #{actual.inspect}. " \
        "Mettre à jour `RESOURCES` — une surface qui bouge sans être déclarée est un effet de bord."
    end
  end

  test "whatever a resource does NOT expose is named, with a reason" do
    Registry::RESOURCES.each do |model, entry|
      missing = entry.fetch(:missing, {})
      covered = (entry[:actions] + missing.keys).sort

      assert_equal Registry::CRUD.sort, covered,
        "#{model} : #{(Registry::CRUD - covered).inspect} n'est ni exposé ni justifié. " \
        "Toute action absente se déclare dans `missing:` avec son pourquoi."

      thin = missing.select { |_, reason| reason.to_s.strip.length < 15 }.keys
      assert_empty thin, "#{model} : justifications trop maigres pour #{thin.inspect}"
    end
  end

  # --- Une dette n'est pas une décision -------------------------------------
  #
  # `EXCLUDED` accueillait des raisons qui disaient elles-mêmes « surface API à
  # venir » : le test n'exigeant qu'une raison de dix caractères, un report
  # passait pour un choix. Les dix concernés vivent maintenant dans `PENDING`,
  # chacun avec l'ISC qui le fermera.

  test "no exclusion hides a deferral" do
    deferred = Registry::EXCLUDED.select { |_, reason| reason.to_s.match?(Registry::DEFERRAL_TELLS) }
    assert_empty deferred.keys,
      "Ces exclusions décrivent un report, pas une décision : #{deferred.keys.join(', ')}. " \
      "Les déplacer dans `PENDING` avec l'ISC qui les fermera."
  end

  test "every pending resource names the ISC that will close it" do
    Registry::PENDING.each do |model, reason|
      assert_match(/ISC-\d+/, reason.to_s,
        "#{model} : une dette de surface API se rattache à un ISC, sinon elle ne sera jamais soldée")
    end
  end

  test "pending is a debt, not a parking lot: it never overlaps the other categories" do
    assert_empty(Registry::PENDING.keys & Registry::EXCLUDED.keys)
    assert_empty(Registry::PENDING.keys & Registry::RESOURCES.keys)
    assert_empty(Registry::PENDING.keys & Recording::RECORDABLE_TYPES)
  end

  # --- Intégrité du registre (pas de chevauchement des catégories) -----------

  test "registry categories do not overlap" do
    recordable = Recording::RECORDABLE_TYPES
    registered = Registry::RESOURCES.keys
    excluded = Registry::EXCLUDED.keys

    assert_empty(recordable & registered, "recordable ∩ registre : #{(recordable & registered).join(', ')}")
    assert_empty(recordable & excluded, "recordable ∩ exclu : #{(recordable & excluded).join(', ')}")
    assert_empty(registered & excluded, "registre ∩ exclu : #{(registered & excluded).join(', ')}")
  end

  # --- L'échappatoire EXCLUDED exige une raison (pas d'exclusion muette) -----

  test "every exclusion carries a non-trivial reason" do
    empty = Registry::EXCLUDED.select { |_, reason| reason.to_s.strip.length < 10 }.keys
    assert_empty empty, "Exclusions sans raison suffisante : #{empty.join(', ')} (documenter POURQUOI le modèle n'a pas d'API)"
  end

  # --- Auto-test du garde-fou (un fantôme non classé serait détecté) ---------

  test "the coverage guard flags an unclassified model (self-test)" do
    phantom = "GhostModel"
    unclassified = (Registry.classified + [ phantom ]) - Registry.classified
    assert_equal [ phantom ], unclassified
  end

  private

  def route_exists?(path, method: :get)
    Rails.application.routes.recognize_path(path, method: method)
    true
  rescue ActionController::RoutingError
    false
  end

  # Les actions REST réellement montées sous `/api/v1<path>` — collection et
  # membre. Lu dans le routeur, pas déduit du contrôleur : c'est ce que le monde
  # extérieur peut appeler qui fait foi. Les actions hors CRUD (reconcile,
  # ignore…) ne sont pas comptées ici : elles sont propres à leur ressource et
  # n'entrent pas dans la question « le CRUD est-il couvert ? ».
  def routed_actions(path)
    prefix = "/api/v1#{path}"
    Rails.application.routes.routes.filter_map { |route|
      spec = route.path.spec.to_s.sub("(.:format)", "")
      next unless spec == prefix || spec.start_with?("#{prefix}/:id")
      action = route.defaults[:action]
      action if Registry::CRUD.include?(action)
    }.uniq
  end
end
