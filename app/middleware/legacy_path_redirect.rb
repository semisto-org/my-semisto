# Michael, 2026-10-27 — « tout le code ET les URLs doivent être en anglais ».
# Les chemins en français (/sondage, /avis, /messagerie, /carnets…) sont passés
# en anglais dans config/routes.rb. Les liens déjà partis, eux, ne changent
# pas : emails d'avis, de sondage, de paiement ou d'inscription, favoris,
# onglets restés ouverts, appels d'API écrits à la main. Ce middleware les
# rattrape AVANT le routeur et renvoie vers le nouveau chemin, paramètres et
# query string compris :
#   - 301 pour GET/HEAD (ce qu'un navigateur suit et mémorise) ;
#   - 308 pour le reste : contrairement au 301, il garde la méthode et le corps,
#     si bien qu'un formulaire chargé avant le déploiement aboutit encore.
#
# La table ne contient QUE des chemins qui n'existent plus : aucun ne peut
# masquer une route vivante (test/middleware/legacy_path_redirect_test.rb le
# vérifie, ainsi que l'existence de chaque cible). Elle ne se rallonge pas : un
# nouveau chemin naît en anglais.
#
# Quand plusieurs motifs conviennent (`/carnets/:id` et `/carnets/proposer`),
# le plus précis gagne : celui qui a le plus de segments fixes.
#
# The React screens have their own table, shared with the React router
# (frontend/src/app/legacyPaths.ts): config/legacy_screen_paths.json, whose
# paths are relative to `/app` (Michael, 2026-12-30). It is just as closed.
require "json"

class LegacyPathRedirect
  SCREEN_PATHS = JSON.parse(File.read(File.expand_path("../../config/legacy_screen_paths.json", __dir__)))
                     .map { |old, new| [ "/app#{old}", "/app#{new}" ] }.freeze

  # The API paths of the screens, relative to `/api/v1`: a tab opened before the
  # deploy still calls them. Closed as well.
  API_PATHS = JSON.parse(File.read(File.expand_path("../../config/legacy_api_paths.json", __dir__)))
                  .map { |old, new| [ "/api/v1#{old}", "/api/v1#{new}" ] }.freeze

  # The query parameters of the screens and of their API calls, renamed the same
  # day: `names` first, then the `values` of a (renamed) parameter. Shared with
  # the React router too.
  QUERY = JSON.parse(File.read(File.expand_path("../../config/legacy_query_params.json", __dir__))).freeze

  PATHS = [
    [ "/academio/experience/deuxiemes-samedis", "/academio/experience/second-saturdays" ],
    [ "/academio/experience/formateurs", "/academio/experience/trainers" ],
    [ "/academio/experience/formateurs/:id/regenerate_link", "/academio/experience/trainers/:id/regenerate_link" ],
    [ "/academio/experience/formateurs/:id/send_invitation", "/academio/experience/trainers/:id/send_invitation" ],
    [ "/academio/experience/propositions/:id", "/academio/experience/proposals/:id" ],
    [ "/academio/experience/propositions/:id/annuler", "/academio/experience/proposals/:id/cancel" ],
    [ "/academio/experience/propositions/:id/decline", "/academio/experience/proposals/:id/decline" ],
    [ "/academio/experience/propositions/:id/select", "/academio/experience/proposals/:id/select" ],
    [ "/academio/experience/repartition", "/academio/experience/share-rules" ],
    [ "/academio/personnes/formateurs", "/academio/people/trainers" ],
    [ "/academio/personnes/lieux", "/academio/people/venues" ],
    [ "/accueil", "/home" ],
    [ "/accueil/travail", "/" ],
    [ "/adherer/:hub", "/join/:hub" ],
    [ "/administratio/budget/approbation", "/administratio/budget/approval" ],
    [ "/administratio/budget/lignes", "/administratio/budget/lines" ],
    [ "/administratio/budget/lignes/:id", "/administratio/budget/lines/:id" ],
    [ "/administratio/caisse", "/administratio/cash" ],
    [ "/administratio/effectif_requests/:id/accept", "/administratio/full-member-requests/:id/accept" ],
    [ "/administratio/effectif_requests/:id/decline", "/administratio/full-member-requests/:id/decline" ],
    [ "/administratio/exercices", "/administratio/fiscal-years" ],
    [ "/administratio/exercices/:id", "/administratio/fiscal-years/:id" ],
    [ "/administratio/exercices/:id/annexe", "/administratio/fiscal-years/:id/annex" ],
    [ "/administratio/exercices/:id/approbation", "/administratio/fiscal-years/:id/approval" ],
    [ "/administratio/exercices/:id/close", "/administratio/fiscal-years/:id/close" ],
    [ "/administratio/exercices/:id/comptes", "/administratio/fiscal-years/:id/accounts" ],
    [ "/administratio/exercices/:id/reopen", "/administratio/fiscal-years/:id/reopen" ],
    [ "/administratio/expenses/:id/champ", "/administratio/expenses/:id/field" ],
    [ "/administratio/factures-peppol", "/administratio/peppol-invoices" ],
    [ "/administratio/factures-peppol/:id/attach", "/administratio/peppol-invoices/:id/attach" ],
    [ "/administratio/factures-peppol/:id/convert", "/administratio/peppol-invoices/:id/convert" ],
    [ "/administratio/factures-peppol/:id/ignore", "/administratio/peppol-invoices/:id/ignore" ],
    [ "/administratio/factures-peppol/:id/restore", "/administratio/peppol-invoices/:id/restore" ],
    [ "/administratio/factures-peppol/recuperer", "/administratio/peppol-invoices/fetch" ],
    [ "/administratio/fournisseurs", "/administratio/suppliers" ],
    [ "/administratio/fournisseurs/:id", "/administratio/suppliers/:id" ],
    [ "/administratio/fournisseurs/par-nom", "/administratio/suppliers/by-name" ],
    [ "/administratio/gouvernance", "/administratio/governance" ],
    [ "/administratio/gouvernance/confirm_ubo", "/administratio/governance/confirm_ubo" ],
    [ "/administratio/gouvernance/registre", "/administratio/governance/registry" ],
    [ "/administratio/imports-coda", "/administratio/coda-imports" ],
    [ "/administratio/imports-coda/:id", "/administratio/coda-imports/:id" ],
    [ "/administratio/mandats", "/administratio/mandates" ],
    [ "/administratio/mandats/:id", "/administratio/mandates/:id" ],
    [ "/administratio/mandats/:id/edit", "/administratio/mandates/:id/edit" ],
    [ "/administratio/mandats/new", "/administratio/mandates/new" ],
    [ "/administratio/revenues/:id/champ", "/administratio/revenues/:id/field" ],
    [ "/administratio/subsides", "/administratio/subsidies" ],
    [ "/administratio/subsides/:id", "/administratio/subsidies/:id" ],
    [ "/administratio/subsides/:id/edit", "/administratio/subsidies/:id/edit" ],
    [ "/administratio/subsides/:id/link", "/administratio/subsidies/:id/link" ],
    [ "/administratio/subsides/:id/unlink", "/administratio/subsidies/:id/unlink" ],
    [ "/administratio/subsides/new", "/administratio/subsidies/new" ],
    [ "/administratio/tva", "/administratio/vat" ],
    [ "/administratio/tva/declaration", "/administratio/vat/declaration" ],
    [ "/administratio/tva/intervat", "/administratio/vat/intervat" ],
    [ "/administratio/tva/listing", "/administratio/vat/listing" ],
    [ "/administratio/tva/pieces/:kind/:id/champ", "/administratio/vat/documents/:kind/:id/field" ],
    [ "/administratio/tva/regularisation", "/administratio/vat/adjustment" ],
    [ "/administratio/tva/regularisation/:adjustment_id", "/administratio/vat/adjustment/:adjustment_id" ],
    [ "/administratio/volontaires", "/administratio/volunteers" ],
    [ "/administratio/volontaires/forfaits", "/administratio/volunteers/allowances" ],
    [ "/administratio/volontaires/forfaits/:id", "/administratio/volunteers/allowances/:id" ],
    [ "/adresse/confirmer", "/email-address/confirm" ],
    [ "/api/v1/administratio/declarations-tva", "/api/v1/administratio/vat-declarations" ],
    [ "/api/v1/administratio/declarations-tva/:id", "/api/v1/administratio/vat-declarations/:id" ],
    [ "/api/v1/administratio/effectif_requests/:id/accept", "/api/v1/administratio/full-member-requests/:id/accept" ],
    [ "/api/v1/administratio/effectif_requests/:id/decline", "/api/v1/administratio/full-member-requests/:id/decline" ],
    [ "/api/v1/administratio/exercices", "/api/v1/administratio/fiscal-years" ],
    [ "/api/v1/administratio/exercices/:id", "/api/v1/administratio/fiscal-years/:id" ],
    [ "/api/v1/administratio/exercices/:id/close", "/api/v1/administratio/fiscal-years/:id/close" ],
    [ "/api/v1/administratio/exercices/:id/comptes", "/api/v1/administratio/fiscal-years/:id/accounts" ],
    [ "/api/v1/administratio/exercices/:id/reopen", "/api/v1/administratio/fiscal-years/:id/reopen" ],
    [ "/api/v1/administratio/gouvernance/registre", "/api/v1/administratio/governance/registry" ],
    [ "/api/v1/administratio/mandats", "/api/v1/administratio/mandates" ],
    [ "/api/v1/administratio/mandats/:id", "/api/v1/administratio/mandates/:id" ],
    [ "/api/v1/administratio/regularisations-tva", "/api/v1/administratio/vat-adjustments" ],
    [ "/api/v1/administratio/regularisations-tva/:id", "/api/v1/administratio/vat-adjustments/:id" ],
    [ "/api/v1/administratio/subsides", "/api/v1/administratio/subsidies" ],
    [ "/api/v1/administratio/subsides/:id", "/api/v1/administratio/subsidies/:id" ],
    [ "/api/v1/administratio/subsides/:id/link", "/api/v1/administratio/subsidies/:id/link" ],
    [ "/api/v1/administratio/subsides/:id/unlink", "/api/v1/administratio/subsidies/:id/unlink" ],
    [ "/api/v1/administratio/transactions/:id/propositions", "/api/v1/administratio/transactions/:id/proposals" ],
    [ "/api/v1/administratio/tva", "/api/v1/administratio/vat" ],
    [ "/api/v1/administratio/tva/intervat", "/api/v1/administratio/vat/intervat" ],
    [ "/api/v1/administratio/tva/listing", "/api/v1/administratio/vat/listing" ],
    [ "/api/v1/administratio/tva/listing/xml", "/api/v1/administratio/vat/listing/xml" ],
    [ "/api/v1/asbl/effectif_requests", "/api/v1/asbl/full_member_requests" ],
    [ "/api/v1/contacto/contacts/doublons", "/api/v1/contacto/contacts/duplicates" ],
    [ "/api/v1/hub_settings/carnet_requests", "/api/v1/hub_settings/notebook_requests" ],
    [ "/api/v1/hub_settings/carnet_requests/:id", "/api/v1/hub_settings/notebook_requests/:id" ],
    [ "/api/v1/hub_settings/carnet_requests/:id/close", "/api/v1/hub_settings/notebook_requests/:id/close" ],
    [ "/api/v1/hub_settings/carnet_requests/:id/fulfill", "/api/v1/hub_settings/notebook_requests/:id/fulfill" ],
    [ "/api/v1/hub_settings/carnet_requests/:id/reopen", "/api/v1/hub_settings/notebook_requests/:id/reopen" ],
    [ "/api/v1/hub_settings/carnet_team", "/api/v1/hub_settings/notebook_team" ],
    [ "/api/v1/hub_settings/carnets", "/api/v1/hub_settings/notebooks" ],
    [ "/api/v1/hub_settings/carnets/:id", "/api/v1/hub_settings/notebooks/:id" ],
    [ "/api/v1/hub_settings/carnets/:id/decline", "/api/v1/hub_settings/notebooks/:id/decline" ],
    [ "/api/v1/hub_settings/carnets/:id/publish", "/api/v1/hub_settings/notebooks/:id/publish" ],
    [ "/api/v1/hub_settings/carnets/:id/step", "/api/v1/hub_settings/notebooks/:id/step" ],
    [ "/api/v1/hub_settings/carnets/:id/unpublish", "/api/v1/hub_settings/notebooks/:id/unpublish" ],
    [ "/api/v1/uploads/:upload_id/transcript/relance", "/api/v1/uploads/:upload_id/transcript/retry" ],
    [ "/avis/:token", "/feedback/:token" ],
    [ "/carnets", "/notebooks" ],
    [ "/carnets/:id", "/notebooks/:id" ],
    [ "/carnets/:id/couverture", "/notebooks/:id/cover" ],
    [ "/carnets/:id/lecture", "/notebooks/:id/read" ],
    [ "/carnets/:id/merci", "/notebooks/:id/thank" ],
    [ "/carnets/atelier", "/notebooks/workshop" ],
    [ "/carnets/atelier/:id/a-retravailler", "/notebooks/workshop/:id/request-changes" ],
    [ "/carnets/atelier/:id/decline", "/notebooks/workshop/:id/decline" ],
    [ "/carnets/atelier/:id/manuscrit", "/notebooks/workshop/:id/manuscript" ],
    [ "/carnets/atelier/:id/manuscrit-valide", "/notebooks/workshop/:id/approve-manuscript" ],
    [ "/carnets/atelier/:id/publier", "/notebooks/workshop/:id/publish" ],
    [ "/carnets/atelier/:id/sujet-valide", "/notebooks/workshop/:id/approve-topic" ],
    [ "/carnets/demandes", "/notebooks/requests" ],
    [ "/carnets/demandes/:id", "/notebooks/requests/:id" ],
    [ "/carnets/demandes/:id/vote", "/notebooks/requests/:id/vote" ],
    [ "/carnets/proposer", "/notebooks/propose" ],
    [ "/carnets/propositions", "/notebooks/proposals" ],
    [ "/carnets/propositions/:id", "/notebooks/proposals/:id" ],
    [ "/carnets/propositions/:id/manuscrit", "/notebooks/proposals/:id/manuscript" ],
    [ "/conceptio/demandes", "/conceptio/requests" ],
    [ "/contacto/doublons", "/contacto/duplicates" ],
    [ "/experience/:activity_id/frais", "/experience/:activity_id/expenses" ],
    [ "/experience/:activity_id/frais/:expense_id", "/experience/:activity_id/expenses/:expense_id" ],
    [ "/experience/:token/proposer", "/experience/:token/propose" ],
    [ "/experience/:token/propositions", "/experience/:token/proposals" ],
    [ "/experience/:token/propositions/:id", "/experience/:token/proposals/:id" ],
    [ "/experience/:token/propositions/:id/modifier", "/experience/:token/proposals/:id/edit" ],
    [ "/experience/:token/propositions/:id/retirer", "/experience/:token/proposals/:id/withdraw" ],
    [ "/financio/couts-et-budget", "/app/finances/costs-and-budget" ],
    [ "/financio/decider", "/app/finances/decide" ],
    [ "/financio/depenses-prevues/new", "/app/finances/planned-expenses/new" ],
    [ "/financio/deplacements", "/app/finances/mileage" ],
    [ "/financio/methode", "/app/finances/method" ],
    [ "/financio/pieces", "/app/finances/records" ],
    [ "/financio/recettes-depenses", "/app/finances/ledger" ],
    [ "/financio/semos/signalements/:id/ecarter", "/financio/semos/flags/:id/reject" ],
    [ "/financio/semos/signalements/:id/valider", "/financio/semos/flags/:id/clear" ],
    [ "/financio/tresorerie", "/app/finances/treasury" ],
    [ "/hub_settings/carnet_requests", "/hub_settings/notebook_requests" ],
    [ "/hub_settings/carnet_requests/:id", "/hub_settings/notebook_requests/:id" ],
    [ "/hub_settings/carnet_requests/:id/close", "/hub_settings/notebook_requests/:id/close" ],
    [ "/hub_settings/carnet_requests/:id/fulfill", "/hub_settings/notebook_requests/:id/fulfill" ],
    [ "/hub_settings/carnet_requests/:id/reopen", "/hub_settings/notebook_requests/:id/reopen" ],
    [ "/hub_settings/carnet_team", "/hub_settings/notebook_team" ],
    [ "/hub_settings/carnets", "/hub_settings/notebooks" ],
    [ "/hub_settings/carnets/:id", "/hub_settings/notebooks/:id" ],
    [ "/hub_settings/carnets/:id/decline", "/hub_settings/notebooks/:id/decline" ],
    [ "/hub_settings/carnets/:id/edit", "/hub_settings/notebooks/:id/edit" ],
    [ "/hub_settings/carnets/:id/publish", "/hub_settings/notebooks/:id/publish" ],
    [ "/hub_settings/carnets/:id/unpublish", "/hub_settings/notebooks/:id/unpublish" ],
    [ "/hub_settings/carnets/new", "/hub_settings/notebooks/new" ],
    [ "/hub_settings/semos_outlets/bons/:redemption_id/annule", "/hub_settings/semos_outlets/vouchers/:redemption_id/cancel" ],
    [ "/hub_settings/semos_outlets/bons/:redemption_id/remis", "/hub_settings/semos_outlets/vouchers/:redemption_id/honor" ],
    [ "/inscription/:token", "/registration/:token" ],
    [ "/inscription/:token/code", "/registration/:token/code" ],
    [ "/inscription/:token/merci", "/registration/:token/thanks" ],
    [ "/membership/effectif_request", "/membership/full-member-request" ],
    [ "/messagerie", "/messaging" ],
    [ "/messagerie/fils", "/messaging/threads" ],
    [ "/messagerie/pings/:id", "/messaging/pings/:id" ],
    [ "/messagerie/pings/:id/fils/:fil", "/messaging/pings/:id/threads/:fil" ],
    [ "/messagerie/pings/:id/recherche", "/messaging/pings/:id/search" ],
    [ "/messagerie/salons/:id", "/messaging/channels/:id" ],
    [ "/messagerie/salons/:id/fils/:fil", "/messaging/channels/:id/threads/:fil" ],
    [ "/messagerie/salons/:id/recherche", "/messaging/channels/:id/search" ],
    [ "/my/carnets", "/my/notebooks" ],
    [ "/my/carnets/:id", "/my/notebooks/:id" ],
    [ "/my/carnets/:id/couverture", "/my/notebooks/:id/cover" ],
    [ "/my/carnets/:id/lecture", "/my/notebooks/:id/read" ],
    [ "/my/carnets/:id/merci", "/my/notebooks/:id/thank" ],
    [ "/my/carnets/atelier", "/my/notebooks/workshop" ],
    [ "/my/carnets/atelier/:id/a-retravailler", "/my/notebooks/workshop/:id/request-changes" ],
    [ "/my/carnets/atelier/:id/decline", "/my/notebooks/workshop/:id/decline" ],
    [ "/my/carnets/atelier/:id/manuscrit", "/my/notebooks/workshop/:id/manuscript" ],
    [ "/my/carnets/atelier/:id/manuscrit-valide", "/my/notebooks/workshop/:id/approve-manuscript" ],
    [ "/my/carnets/atelier/:id/publier", "/my/notebooks/workshop/:id/publish" ],
    [ "/my/carnets/atelier/:id/sujet-valide", "/my/notebooks/workshop/:id/approve-topic" ],
    [ "/my/carnets/demandes", "/my/notebooks/requests" ],
    [ "/my/carnets/demandes/:id", "/my/notebooks/requests/:id" ],
    [ "/my/carnets/demandes/:id/vote", "/my/notebooks/requests/:id/vote" ],
    [ "/my/carnets/proposer", "/my/notebooks/propose" ],
    [ "/my/carnets/propositions", "/my/notebooks/proposals" ],
    [ "/my/carnets/propositions/:id", "/my/notebooks/proposals/:id" ],
    [ "/my/carnets/propositions/:id/manuscrit", "/my/notebooks/proposals/:id/manuscript" ],
    [ "/my/depuis-terranova", "/my/from-app" ],
    [ "/my/experience/:activity_id/frais", "/my/experience/:activity_id/expenses" ],
    [ "/my/experience/:activity_id/frais/:expense_id", "/my/experience/:activity_id/expenses/:expense_id" ],
    [ "/my/membership/effectif_request", "/my/membership/full-member-request" ],
    [ "/my/nouvelles/:id", "/my/news/:id" ],
    [ "/my/semos/charte", "/my/semos/charter" ],
    [ "/my/semos/depenser", "/my/semos/spend" ],
    [ "/my/semos/depenser/:id", "/my/semos/spend/:id" ],
    [ "/my/semos/envoyer", "/my/semos/send" ],
    [ "/my/timesheets/:id/champ", "/my/timesheets/:id/field" ],
    [ "/notifications/panneau", "/notifications/panel" ],
    [ "/nouvelles/:id", "/news/:id" ],
    [ "/nurserio/retraits", "/nurserio/pickups" ],
    [ "/participant_lists/:participant_list_id/jour-j", "/participant_lists/:participant_list_id/day-of" ],
    [ "/participant_lists/:participant_list_id/jour-j/toggle", "/participant_lists/:participant_list_id/day-of/toggle" ],
    [ "/payer/:token", "/pay/:token" ],
    [ "/payer/:token/checkout", "/pay/:token/checkout" ],
    [ "/playbook/chapitres", "/playbook/chapters" ],
    [ "/playbook/chapitres/:id", "/playbook/chapters/:id" ],
    [ "/playbook/chapitres/:id/deplacer", "/playbook/chapters/:id/move" ],
    [ "/playbook/chapitres/:id/edit", "/playbook/chapters/:id/edit" ],
    [ "/playbook/chapitres/:playbook_chapter_id/coauthors", "/playbook/chapters/:playbook_chapter_id/coauthors" ],
    [ "/playbook/chapitres/:playbook_chapter_id/coauthors/:id", "/playbook/chapters/:playbook_chapter_id/coauthors/:id" ],
    [ "/playbook/chapitres/:playbook_chapter_id/pages", "/playbook/chapters/:playbook_chapter_id/pages" ],
    [ "/playbook/chapitres/:playbook_chapter_id/pages/new", "/playbook/chapters/:playbook_chapter_id/pages/new" ],
    [ "/playbook/chapitres/new", "/playbook/chapters/new" ],
    [ "/playbook/corbeille", "/playbook/trash" ],
    [ "/playbook/pages/:id/deplacer", "/playbook/pages/:id/move" ],
    [ "/playbook/pages/:id/historique", "/playbook/pages/:id/history" ],
    [ "/playbook/pages/:id/lu", "/playbook/pages/:id/read" ],
    [ "/projects/:project_id/chat/salons", "/projects/:project_id/chat/channels" ],
    [ "/semos/charte", "/semos/charter" ],
    [ "/semos/depenser", "/semos/spend" ],
    [ "/semos/depenser/:id", "/semos/spend/:id" ],
    [ "/semos/envoyer", "/semos/send" ],
    [ "/sondage/:token", "/poll/:token" ],
    [ "/vaults/:id/apercu", "/vaults/:id/preview" ],
    # Les chapitres du guide des Semos : leur clé est le dernier segment.
    [ "/my/semos/guide/pourquoi", "/my/semos/guide/why" ],
    [ "/my/semos/guide/gagner", "/my/semos/guide/earn" ],
    [ "/my/semos/guide/depenser", "/my/semos/guide/spend" ],
    [ "/my/semos/guide/fonte", "/my/semos/guide/demurrage" ],
    [ "/my/semos/guide/decouvert", "/my/semos/guide/overdraft" ],
    [ "/my/semos/guide/charte", "/my/semos/guide/charter" ],
    [ "/my/semos/guide/registre", "/my/semos/guide/ledger" ],
    [ "/my/semos/guide/pilotage", "/my/semos/guide/governance" ],
    [ "/semos/guide/pourquoi", "/semos/guide/why" ],
    [ "/semos/guide/gagner", "/semos/guide/earn" ],
    [ "/semos/guide/depenser", "/semos/guide/spend" ],
    [ "/semos/guide/fonte", "/semos/guide/demurrage" ],
    [ "/semos/guide/decouvert", "/semos/guide/overdraft" ],
    [ "/semos/guide/charte", "/semos/guide/charter" ],
    [ "/semos/guide/registre", "/semos/guide/ledger" ],
    [ "/semos/guide/pilotage", "/semos/guide/governance" ],
    [ "/ouvrir/brouillon/:id", "/open/draft/:id" ],
    [ "/ouvrir/message_garde/:id", "/open/saved_message/:id" ],
    [ "/ouvrir/nouveau_message/:id", "/open/new_message/:id" ],
    [ "/ouvrir/projet/:id", "/open/project/:id" ],
    [ "/ouvrir/:type/:id", "/open/:type/:id" ],
    [ "/my/missions/hero-du-mois", "/my/missions/hero-month" ],
    [ "/missions/hero-du-mois", "/missions/hero-month" ],
    [ "/my/experience/:activity_id/presences", "/my/experience/:activity_id/attendance" ],
    [ "/experience/:activity_id/presences", "/experience/:activity_id/attendance" ],
    *SCREEN_PATHS, *API_PATHS
  ].freeze

  Rule = Struct.new(:regexp, :target, :static_segments)

  RULES = PATHS.map do |old, new|
    pattern = old.split("/").map { |seg| seg.start_with?(":") ? "(?<#{seg[1..]}>[^/]+)" : Regexp.escape(seg) }.join("/")
    Rule.new(%r{\A#{pattern}(?<format>\.[A-Za-z0-9]+)?\z}, new, old.split("/").count { |seg| !seg.empty? && !seg.start_with?(":") })
  end.sort_by { |rule| -rule.static_segments }.freeze

  def self.target_for(path)
    RULES.each do |rule|
      match = rule.regexp.match(path) or next
      return rule.target.gsub(%r{:(\w+)}) { match[$1] } + match[:format].to_s
    end
    nil
  end

  # A parsed query (`{ "piece" => "nouvelle" }`) in its current words. A current
  # name already present wins over its former one.
  def self.current_params(params)
    params.each_with_object({}) do |(name, value), current|
      renamed = QUERY["names"].fetch(name, name)
      next if renamed != name && params.key?(renamed)

      current[renamed] = value.is_a?(Array) ? value.map { |v| current_value(renamed, v) } : current_value(renamed, value)
    end
  end

  # The same for a raw query string, pair by pair: order, arrays and encoding are
  # untouched, and the string comes back as is when nothing in it is old.
  def self.current_query(query)
    pairs = query.split("&")
    names = pairs.map { |pair| pair.split("=", 2).first }
    pairs.filter_map do |pair|
      key, value = pair.split("=", 2)
      name, suffix = key.to_s.match(/\A([^\[%]*)(.*)\z/m).captures
      renamed = QUERY["names"].fetch(name, name)
      next if renamed != name && names.include?(renamed + suffix)

      value = current_value(renamed, value)
      value.nil? ? renamed + suffix : "#{renamed}#{suffix}=#{value}"
    end.join("&")
  end

  def self.current_value(name, value) = QUERY["values"].dig(name, value) || value

  def initialize(app)
    @app = app
  end

  def call(env)
    request = Rack::Request.new(env)
    return @app.call(env) if design_host?(request)

    target = self.class.target_for(request.path_info)
    query = current_query_of(request, target || request.path_info)
    unless target
      return @app.call(env) if query == request.query_string
      # An API call is answered at once: a redirect would only cost a round trip.
      return @app.call(env.merge("QUERY_STRING" => query)) if request.path_info.start_with?("/api/")
    end

    location = request.script_name + (target || request.path_info)
    location += "?#{query}" if query.present?
    status = request.get? || request.head? ? 301 : 308
    [ status, { "location" => location, "content-type" => "text/html" }, [] ]
  end

  private

  # Only the React screens and the API changed their parameters: the v1 pages
  # and the public ones keep theirs.
  def current_query_of(request, path)
    query = request.query_string.to_s
    return query unless request.get? || request.head?
    return query unless path.start_with?("/app/", "/api/v1/")

    self.class.current_query(query)
  end

  # La vitrine des plans publiés (#1326) : à la racine, tout segment y est un
  # slug, et rien de l'app interne n'y est monté.
  def design_host?(request)
    request.host.to_s == (ENV["DESIGN_HOST"].presence || "design.semisto.org") ||
      request.host.to_s.start_with?("design.")
  end
end
