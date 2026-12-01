# Phase 7.4 — import du catalogue botanique legacy (`plant_*`) vers Planto.
#
#   LEGACY_DATABASE_URL=postgres://…/terranova_prod bin/rails legacy:plants
#
# L'import est IDEMPOTENT (rejouable sans doublon, cf. Legacy::PlantImporter) :
# on peut le relancer après avoir corrigé/complété la source. L'extraction lit un
# dump ou une réplica en lecture seule de l'ancienne base (jamais la prod vivante
# directement en écriture — l'import n'écrit que dans Terranova-2026).
namespace :legacy do
  # Hub cible des imports hub-scopés : HUB_SLUG, ou l'unique hub existant.
  def legacy_target_hub
    return Hub.find_by!(slug: ENV["HUB_SLUG"]) if ENV["HUB_SLUG"].present?
    raise "Plusieurs hubs — préciser HUB_SLUG=…" if Hub.count > 1
    Hub.first!
  end

  desc "Importe l'identité legacy (members + rôles → Member/User/grants, contacts + tags → Contacto). Requiert LEGACY_DATABASE_URL."
  task identity: :environment do
    hub = legacy_target_hub
    extractor = Legacy::IdentityExtractor.new
    puts "[legacy:identity] hub cible : #{hub.name} (#{hub.slug})"

    puts "[legacy:identity] members + rôles…"
    members = extractor.members
    importer = Legacy::MemberImporter.new(default_hub: hub)
    importer.run(members)
    puts JSON.pretty_generate(importer.summary)

    puts "[legacy:identity] contacts + tags (orgs d'abord)…"
    contacts = extractor.contacts
    contact_importer = Legacy::ContactImporter.new(hub: hub)
    report = contact_importer.run(contacts)
    puts JSON.pretty_generate(report.to_h.merge(
      links_created: contact_importer.links_created,
      tags_added: contact_importer.tags_added,
      deleted_contacts_excluded: extractor.deleted_contacts_excluded
    ))

    # Phase 9.4 (ISC-229) — facette PORTAIL des contacts → Member (annuaire My
    # Semisto). Mêmes lignes `contacts` ; l'importeur ne retient que les profils.
    puts "[legacy:identity] profils portail → Member…"
    profile_importer = Legacy::ContactProfileImporter.new
    profile_importer.run(contacts)
    puts JSON.pretty_generate(profile_importer.report.to_h)
  end

  desc "Importe la chaîne Academy legacy → Academio. Requiert LEGACY_DATABASE_URL (+ identité importée avant, pour les contacts des inscriptions)."
  task academy: :environment do
    hub = legacy_target_hub
    creator = hub.memberships.find_by!(role: "admin").user
    extractor = Legacy::AcademyExtractor.new
    puts "[legacy:academy] hub=#{hub.slug} creator=#{creator.email_address}"

    collections = extractor.collections
    collections.each { |k, rows| puts "  #{k}: #{rows.size} lignes" }
    puts "  exclusions soft-delete (M5, cascade) : #{extractor.exclusions.inspect}"

    summary = Legacy::AcademyImporter.new(hub: hub, creator: creator).run(**collections)
    puts JSON.pretty_generate(summary)

    puts "[legacy:academy] volet finances (catégories, paiements, Stripe M4)…"
    finances = Legacy::Academy::RegistrationFinancesImporter.new
    finances.run(extractor.finances)
    puts JSON.pretty_generate(finances.report.to_h)
    total_paid = Payment.where(status: "paid").sum(:amount_cents)
    puts "[legacy:academy] total payé importé : #{format("%.2f", total_paid / 100.0)} € — attendu legacy : SELECT SUM(amount_paid) sur les inscriptions vivantes"

    puts "[legacy:academy] idées d'activités (backlog IdeaNote, hub-scopé)…"
    ideas = Legacy::Academy::IdeaNoteImporter.new(hub: hub).run(extractor.idea_notes)
    puts JSON.pretty_generate(ideas.to_h)

    unresolved = LegacyUnresolvedRef.where("from_table LIKE 'academy%'").count
    puts "[legacy:academy] refs non résolues : #{unresolved}"
  end

  desc "Importe la chaîne Design legacy → Conceptio (projets, palettes, plans, docs, réunions, équipe, heures). Requiert LEGACY_DATABASE_URL (+ identité, contacts et Planto importés avant). CONCEPTIO_MEMBER_MAP=slug:id_legacy_members,… pour arbitrer les slugs Notion ambigus des timesheets (ex. michael:26)."
  task conceptio: :environment do
    hub = legacy_target_hub
    creator = hub.memberships.find_by!(role: "admin").user
    extractor = Legacy::ConceptioExtractor.new
    puts "[legacy:conceptio] hub=#{hub.slug} creator=#{creator.email_address}"

    collections = extractor.collections
    collections.each { |k, rows| puts "  #{k}: #{rows.size} lignes" }
    puts "  exclusions soft-delete (M5, cascade) : #{extractor.exclusions.inspect}"
    puts "  non matérialisé (pas de cible v1) : #{extractor.unmaterialized.inspect}"

    overrides = ENV["CONCEPTIO_MEMBER_MAP"].to_s.split(",").filter_map { |pair|
      slug, id = pair.split(":", 2)
      [ slug.strip, id.strip ] if slug.present? && id.present?
    }.to_h

    summary = Legacy::ConceptioImporter.new(hub: hub, creator: creator, member_overrides: overrides).run(**collections)
    puts JSON.pretty_generate(summary)
    unresolved = LegacyUnresolvedRef.where("from_table LIKE 'design%'").count
    puts "[legacy:conceptio] refs non résolues : #{unresolved}"
  end

  # 7b.4-V1.x T2 (ISC-517) — l'AMONT seul. La tâche complète rejoue toute la
  # chaîne Design ; celle-ci ne touche que les six tables construites par la
  # vague V1.x, pour qu'un run de prod reste chirurgical (et lisible dans son
  # rapport). Les projets doivent être importés d'abord — leurs LegacyRef sont
  # la seule façon de rattacher l'amont à son bucket.
  desc "Importe l'AMONT legacy → Conceptio (analyse de site, méthodologie + formulaires, entrevue, notes de terrain, échantillons de sol). Requiert LEGACY_DATABASE_URL et les projets design déjà importés."
  task conceptio_upstream: :environment do
    hub = legacy_target_hub
    creator = hub.memberships.find_by!(role: "admin").user
    extractor = Legacy::ConceptioExtractor.new
    puts "[legacy:conceptio_upstream] hub=#{hub.slug} creator=#{creator.email_address}"

    all = extractor.collections
    upstream = all.slice(:site_analyses, :methodology_items, :analysis_sections,
                         :interviews, :observation_notes, :soil_samples)
    upstream.each { |k, rows| puts "  #{k}: #{rows.size} lignes" }
    puts "  exclusions (M5/absente du snapshot) : #{extractor.exclusions.slice(*extractor.exclusions.keys.grep(/site_analys|methodolog|analysis_sect|interview|observation|soil/)).inspect}"

    before = upstream_counts
    summary = Legacy::ConceptioImporter.new(hub: hub, creator: creator).run(**upstream)
    puts JSON.pretty_generate(summary.slice(:site_analyses, :methodology_items, :analysis_sections,
                                            :interviews, :observation_notes, :soil_samples,
                                            :unknown_methodology_nodes))
    puts "[legacy:conceptio_upstream] avant : #{before.inspect}"
    puts "[legacy:conceptio_upstream] après : #{upstream_counts.inspect}"
    unresolved = LegacyUnresolvedRef.where(from_table: %w[design_site_analyses design_methodology_items
                                                          design_analysis_sections design_interviews
                                                          design_observation_notes design_soil_samples]).count
    puts "[legacy:conceptio_upstream] refs non résolues (réparées au rejeu) : #{unresolved}"
  end

  def upstream_counts
    { site_analyses: SiteAnalysis.count, methodology_items: MethodologyItem.count,
      interviews: Interview.count, observation_notes: ObservationNote.count,
      soil_samples: SoilSample.count }
  end

  desc "Importe les finances legacy → Administratio (comptes, dépenses, notes de frais, recettes, banque + rapprochement, billing_config). Requiert LEGACY_DATABASE_URL (+ identité/academy importées avant, pour contacts et projets)."
  task administratio: :environment do
    hub = legacy_target_hub
    extractor = Legacy::AdministratioExtractor.new
    puts "[legacy:administratio] hub=#{hub.slug}"

    collections = extractor.collections
    collections.each { |k, rows| puts "  #{k}: #{rows.size} lignes" }
    puts "  exclusions soft-delete (M5, cascade) : #{extractor.exclusions.inspect}"

    summary = Legacy::AdministratioImporter.new(hub: hub).run(**collections)
    puts JSON.pretty_generate(summary)

    balance = hub.cash_accounts.sum(&:balance_cents)
    puts "[legacy:administratio] solde agrégé des comptes : #{format("%.2f", balance / 100.0)} € — attendu legacy : SELECT SUM(amount) FROM bank_transactions (+ mouvements de caisse générés)"
    unresolved = LegacyUnresolvedRef.where(from_table: %w[bank_connections bank_transactions bank_reconciliations expenses expense_notes revenues]).count
    puts "[legacy:administratio] refs non résolues (réparées au rejeu) : #{unresolved}"
  end

  desc "Importe le comptoir legacy (shop_products/shop_sales/shop_sale_items) → Administratio : produits, ventes historiques → recettes + caisse. Requiert LEGACY_DATABASE_URL. Jouer APRÈS legacy:administratio (mêmes recettes/caisse)."
  task shop: :environment do
    hub = legacy_target_hub
    extractor = Legacy::ShopExtractor.new
    puts "[legacy:shop] hub=#{hub.slug}"

    collections = extractor.collections
    collections.each { |k, rows| puts "  #{k}: #{rows.size} lignes" }

    products = Legacy::Shop::ProductImporter.new(hub: hub).tap { |i| i.run(collections[:products]) }
    sales    = Legacy::Shop::SaleImporter.new(hub: hub).tap { |i| i.run(collections[:sales]) }
    puts JSON.pretty_generate(products: products.report.to_h, sales: sales.report.to_h)

    generated = ::Revenue.where(hub: hub).where.not(shop_sale_id: nil).count
    ttc = hub.shop_sales.sum(:total_cents)
    puts "[legacy:shop] ventes : #{hub.shop_sales.count} · recettes comptoir générées : #{generated} · total TTC vendu : #{format("%.2f", ttc / 100.0)} €"
    puts "[legacy:shop] double-comptage : aucun (ventes legacy sans revenue_id ; aucune revenue_type='shop_sale' importée par Administratio)."
  end

  desc "Importe le structurel legacy (cercles, pôles, adhésions, to-dos, agenda, annonces, albums, idées, heures) + Knowledge + Stratégie (archives aplaties). Requiert LEGACY_DATABASE_URL (+ identité, Academy et Conceptio importés avant — les porteurs Academy::Training/Design::Project résolvent par LegacyRef). STRUCTUREL_MEMBER_MAP=slug:id_legacy_members,… (fallback CONCEPTIO_MEMBER_MAP) pour arbitrer les slugs Notion ambigus (timesheets racine, assignés des actions — ex. michael:26)."
  task structurel: :environment do
    hub = legacy_target_hub
    creator = hub.memberships.find_by!(role: "admin").user
    extractor = Legacy::StructurelExtractor.new
    puts "[legacy:structurel] hub=#{hub.slug} creator=#{creator.email_address}"
    # Cutover 2026-07-09 : le map absent de l'image Docker a laissé 181 actions
    # sans assigné, en silence — on prévient au lieu de deviner.
    unless File.exist?(Legacy::Structurel::MemberMap.path)
      warn "[legacy:structurel] ⚠️ MEMBER-MAP introuvable (#{Legacy::Structurel::MemberMap.path}) — " \
           "les assignés ambigus resteront non résolus (surcharge : STRUCTUREL_MEMBER_MAP=/chemin.yml)"
    end

    collections = extractor.collections
    collections.each { |k, rows| puts "  #{k}: #{rows.size} lignes" }
    puts "  exclusions soft-delete (M5, cascade) : #{extractor.exclusions.inspect}"
    puts "  timesheets Design::Project dédupliquées (déjà importées par Conceptio) : #{extractor.deduplicated}"
    puts "  non matérialisé (flux/pertes actées/Phase 11) : #{extractor.unmaterialized.inspect}"

    overrides = ENV["STRUCTUREL_MEMBER_MAP"].presence || ENV["CONCEPTIO_MEMBER_MAP"]
    overrides = overrides.to_s.split(",").filter_map { |pair|
      slug, id = pair.split(":", 2)
      [ slug.strip, id.strip ] if slug.present? && id.present?
    }.to_h

    summary = Legacy::StructurelImporter.new(hub: hub, creator: creator, member_overrides: overrides).run(**collections)
    puts JSON.pretty_generate(summary)

    puts "[legacy:structurel] Knowledge (lot B → projet d'archive)…"
    knowledge = Legacy::KnowledgeImporter.new(hub: hub, creator: creator).run(**extractor.knowledge_collections)
    puts JSON.pretty_generate(knowledge)

    puts "[legacy:structurel] Stratégie (Q4 → archive aplatie)…"
    strategy = Legacy::StrategyArchiveImporter.new(hub: hub, creator: creator).run(**extractor.strategy_collections)
    puts JSON.pretty_generate(strategy)

    unresolved = LegacyUnresolvedRef.where(from_table: %w[
      guilds guild_documents pole_projects project_memberships task_lists tasks actions
      events posts albums album_media_items idea_lists idea_items timesheets
      knowledge_sections knowledge_topics
      strategy_deliberations strategy_proposals strategy_frameworks strategy_resources strategy_axes
    ]).count
    puts "[legacy:structurel] refs non résolues (réparées au rejeu) : #{unresolved}"
  end

  desc "C1 — ré-attache les binaires ActiveStorage legacy : volet 1 (attachements directs — justificatifs, silhouettes, fonds de plan, avatars) + volet 2 (binaires document → Upload de la spine). Requiert LEGACY_DATABASE_URL + LEGACY_STORAGE_ROOT (archive storage/ extraite) + les domaines déjà importés."
  task attachments: :environment do
    hub = legacy_target_hub
    creator = hub.memberships.find_by!(role: "admin").user
    puts "[legacy:attachments] hub=#{hub.slug} creator=#{creator.email_address}"

    puts "[legacy:attachments] volet 1 — attachements directs…"
    v1 = Legacy::AttachmentImporter.new.run
    puts JSON.pretty_generate(v1)

    puts "[legacy:attachments] volet 2 — binaires document → Upload (spine)…"
    v2 = Legacy::UploadFilesImporter.new(hub: hub, creator: creator).run
    puts JSON.pretty_generate(v2)

    mismatches = v1[:checksum_mismatches].size + v2[:checksum_mismatches].size
    missing = v1[:missing_files].size + v2[:missing_files].size
    puts "[legacy:attachments] gate binaire (volets 1+2) : #{mismatches.zero? ? "OK — 0 divergence de checksum" : "⚠️ DIVERGENCES : #{mismatches}"}"
    puts "[legacy:attachments] fichiers absents de l'archive : #{missing}"
    puts "[legacy:attachments] volet 2 — différés (cible pas encore importée, rejouables) : #{v2[:deferred]}"
  end

  desc "Importe le catalogue botanique legacy (plant_*) → Planto. Requiert LEGACY_DATABASE_URL."
  task plants: :environment do
    puts "[legacy:plants] extraction depuis LEGACY_DATABASE_URL…"
    collections = Legacy::PlantExtractor.new.collections
    collections.each { |k, rows| puts "  #{k}: #{rows.size} lignes" }

    puts "[legacy:plants] import (étrangleur idempotent, écriture via modèle)…"
    summary = Legacy::PlantImporter.new.run(**collections)

    puts "[legacy:plants] rapport :"
    puts JSON.pretty_generate(summary)
    unresolved = LegacyUnresolvedRef.where(from_table: %w[plant_species plant_varieties plant_common_names plant_references plant_photos plant_notes]).count
    puts "[legacy:plants] refs non résolues (réparées au rejeu) : #{unresolved}"
  end

  desc "Importe la pépinière legacy (nursery_*) → Nurserio (sites/contenants/lots/commandes/lignes). Requiert LEGACY_DATABASE_URL (+ Planto importé avant, pour la résolution des espèces/variétés ; + identité pour résoudre les Members par email)."
  task nurserio: :environment do
    hub = legacy_target_hub
    puts "[legacy:nurserio] hub=#{hub.slug}"

    collections = Legacy::NurserioExtractor.new.collections
    collections.each { |k, rows| puts "  #{k}: #{rows.size} lignes" }

    summary = Legacy::NurserioImporter.new(hub: hub).run(**collections)
    puts JSON.pretty_generate(summary)

    unresolved = LegacyUnresolvedRef.where(from_table: %w[nursery_nurseries nursery_containers nursery_stock_batches nursery_orders nursery_order_lines]).count
    puts "[legacy:nurserio] refs non résolues (réparées au rejeu — dont espèces Planto) : #{unresolved}"
  end

  desc "Purge les refs non résolues devenues résolubles — à lancer APRÈS un rejeu complet " \
       "(gate M6 : le rejeu répare les FK, cette tâche retire les marqueurs devenus stale, " \
       "et le reliquat = le VRAI en-attente d'arbitrage). Mêmes surcharges " \
       "STRUCTUREL_MEMBER_MAP/CONCEPTIO_MEMBER_MAP que les imports."
  task unresolved_sweep: :environment do
    overrides = (ENV["STRUCTUREL_MEMBER_MAP"].presence || ENV["CONCEPTIO_MEMBER_MAP"]).to_s
      .split(",").filter_map { |pair|
        slug, id = pair.split(":", 2)
        [ slug.strip, id.strip ] if slug.present? && id.present?
      }.to_h

    matcher = Object.new.extend(Legacy::Structurel::MemberNameMatching)
    matcher.send(:member_overrides).merge!(overrides)
    matcher.send(:member_email_overrides).merge!(Legacy::Structurel::MemberMap.load)

    swept = 0
    remaining = Hash.new(0)
    LegacyUnresolvedRef.find_each do |ref|
      resolvable =
        if ref.target_table == "members" && !ref.target_legacy_id.match?(/\A\d+\z/)
          member = matcher.send(:member_from_identifier, ref.target_legacy_id)
          # Même règle que ActionImporter#after_import_row : un assignee
          # (TodoAssignment) exige un User — un Member sans compte ne résout pas.
          ref.fk_column == "assignee_name" ? member&.user.present? : member.present?
        else
          LegacyRef.for(ref.target_table, ref.target_legacy_id).present?
        end
      if resolvable
        ref.destroy!
        swept += 1
      else
        remaining["#{ref.from_table}.#{ref.fk_column} → #{ref.target_table}##{ref.target_legacy_id}"] += 1
      end
    end

    puts "[legacy:unresolved_sweep] purgées (résolues au rejeu) : #{swept}"
    puts "[legacy:unresolved_sweep] reliquat réel : #{remaining.values.sum}"
    remaining.sort_by { |_, n| -n }.each { |k, n| puts "  #{n.to_s.rjust(4)}  #{k}" }
  end

  # T1 (DryRunReport) — RUNNER GLOBAL de cutover : enchaîne toute la chaîne
  # d'import dans l'ordre de dépendance, S'ARRÊTE à la première erreur, et
  # imprime un résumé chiffré (étape → statut/durée) en fin. `legacy:conceptio`
  # a été DÉ-GELÉ à la vague 7b.4-V1 (T9 ISC-508 — le gel « prototype » du
  # 2026-07-08 tombait avec la construction de Conceptio) : il joue après
  # plants (Planto pour les items) et AVANT structurel (les porteurs
  # Design::Project résolvent par LegacyRef). Mêmes ENV que les sous-tâches
  # (LEGACY_DATABASE_URL, LEGACY_STORAGE_ROOT, HUB_SLUG, STRUCTUREL_MEMBER_MAP…).
  desc "Runner de cutover — enchaîne toute la chaîne d'import legacy (conceptio inclus depuis 7b.4-V1), s'arrête à la 1re erreur, résumé chiffré final."
  task cutover_replay: :environment do
    chain = %w[identity plants academy conceptio administratio shop structurel nurserio attachments unresolved_sweep]
    results = []
    failed = nil

    chain.each_with_index do |name, i|
      started = Time.current
      puts "\n[legacy:cutover_replay] (#{i + 1}/#{chain.size}) → legacy:#{name}"
      begin
        Rake::Task["legacy:#{name}"].invoke
        results << { step: name, status: "ok", seconds: (Time.current - started).round(1) }
      rescue StandardError => e
        results << { step: name, status: "ERREUR", seconds: (Time.current - started).round(1),
                     error: "#{e.class}: #{e.message.to_s.truncate(200)}" }
        failed = name
        break
      end
    end

    puts "\n═══ Résumé legacy:cutover_replay ═══"
    results.each do |r|
      mark = r[:status] == "ok" ? "OK " : "ÉCHEC"
      line = "  #{mark}  legacy:#{r[:step].ljust(18)} #{r[:seconds]}s"
      line += "  — #{r[:error]}" if r[:error]
      puts line
    end
    ok = results.count { |r| r[:status] == "ok" }
    puts "  → #{ok}/#{chain.size} étapes réussies" \
         "#{failed ? ", ARRÊT sur legacy:#{failed}" : " (chaîne complète)"}."
    puts "  → LegacyUnresolvedRef en base : #{LegacyUnresolvedRef.count}"

    abort("[legacy:cutover_replay] échec sur legacy:#{failed} — chaîne interrompue.") if failed
  end

  desc "Ré-attribue les heures legacy restées au créateur de l'import (marqueur en tête de description). DRY_RUN=0 pour écrire."
  task reattribute_timesheets: :environment do
    dry = ENV["DRY_RUN"] != "0"
    unless File.exist?(Legacy::Structurel::MemberMap.path)
      warn "[legacy:reattribute_timesheets] ⚠️ MEMBER-MAP introuvable (#{Legacy::Structurel::MemberMap.path}) — " \
           "seuls les identifiants résolus par rapprochement de nom seront guéris."
    end

    result = Legacy::TimesheetReattribution.new(dry_run: dry).run

    puts "[legacy:reattribute_timesheets] #{dry ? 'À BLANC (DRY_RUN=0 pour écrire)' : 'ÉCRITURE'}"
    puts "  lignes marquées examinées : #{result.examinees}"
    puts "  ré-attribuées (#{result.reattribuees.values.sum}) :"
    result.reattribuees.sort_by { |_, n| -n }.each { |id, n| puts "    #{n.to_s.rjust(4)}  #{id}" }
    puts "  NON résolues (#{result.non_resolues.values.sum}) :"
    result.non_resolues.sort_by { |_, n| -n }.each { |id, n| puts "    #{n.to_s.rjust(4)}  #{id}" }
  end


  desc "Met à la CORBEILLE les heures legacy d'identifiants donnés (IDENTIFIERS=a,b,c). DRY_RUN=0 pour agir."
  task trash_timesheets: :environment do
    ids = ENV["IDENTIFIERS"].to_s.split(",").map(&:strip).reject(&:blank?)
    abort "IDENTIFIERS=<id1,id2> requis" if ids.empty?
    dry = ENV["DRY_RUN"] != "0"

    # Corbeille et NON destruction : réversible (`restore!`), et le LegacyRef
    # continue de pointer une ligne vivante — un futur rejeu d'import ne
    # recréerait donc pas de doublon.
    total = 0
    ids.each do |id|
      sheets = Timesheet.where("description LIKE ?", "[Membre legacy non rattaché : #{id}%")
                        .joins(:recording).where(recordings: { status: "active" })
                        .includes(:recording)
      puts "  #{sheets.count.to_s.rjust(4)}  #{id}"
      next if dry
      sheets.each { |ts| ts.recording&.trash! if ts.recording&.status == "active" }
      total += sheets.count
    end
    puts "[legacy:trash_timesheets] #{dry ? 'À BLANC (DRY_RUN=0 pour agir)' : "#{total} ligne(s) à la corbeille"}"
  end
end
