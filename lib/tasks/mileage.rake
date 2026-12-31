# Issue #372 — reprise one-shot des notes de frais kilométriques historiques depuis
# l'export CSV de la DB Notion « Remboursements de frais kilométriques (DB Compta) ».
#
#   bin/rails "mileage:import_notion[tmp/notion-km.csv]"        # hub par défaut : semisto-wallonie
#   bin/rails "mileage:import_notion[tmp/notion-km.csv,mon-hub]"
#
# IDEMPOTENT : la clé de reprise est (hub, `KM-n`). Un rejeu met à jour la note
# existante sans jamais dupliquer, et ne recrée pas une Expense déjà générée.
# Les colonnes attendues (tolérantes à la casse et aux accents) :
#   Demandeur/Email · Identifiant/Nom (« KM-12 ») · Kilomètres · Tarif · Montant ·
#   Période · Statut (« Payée ») · Date de création
namespace :mileage do
  desc "Importe l'export CSV Notion des notes de frais kilométriques (idempotent). Args: csv_path[,hub_slug]"
  task :import_notion, %i[csv_path hub_slug] => :environment do |_t, args|
    require "csv"

    path = args[:csv_path].to_s
    abort "[mileage:import_notion] fichier CSV introuvable : #{path}" unless File.exist?(path)

    hub = Hub.find_by!(slug: args[:hub_slug].presence || "semisto-wallonie")
    puts "[mileage:import_notion] hub=#{hub.slug} fichier=#{path}"

    created = updated = skipped = expenses_created = 0

    CSV.foreach(path, headers: true).with_index(2) do |row, line|
      cells = MileageNotionImport.normalize_row(row)
      reference = cells[:reference]
      sequence = reference.to_s[/\d+/]&.to_i

      if sequence.blank? || sequence.zero?
        warn "[mileage:import_notion] ligne #{line} ignorée : identifiant KM-n absent (#{reference.inspect})"
        skipped += 1
        next
      end

      user = MileageNotionImport.find_user(hub, cells[:email])
      if user.nil?
        warn "[mileage:import_notion] ligne #{line} ignorée : aucun membre du hub pour #{cells[:email].inspect}"
        skipped += 1
        next
      end

      claim = hub.mileage_claims.find_or_initialize_by(sequence_number: sequence)
      was_new = claim.new_record?

      claim.user = user
      claim.kilometers = cells[:kilometers]
      claim.rate_cents = cells[:rate_cents] || hub.mileage_rate_cents
      claim.period = cells[:period].presence || reference
      claim.status = cells[:paid] ? "paid" : "submitted"
      claim.created_at = cells[:created_at] if cells[:created_at] && was_new
      claim.paid_on ||= cells[:created_at]&.to_date if cells[:paid]
      claim.save!

      # Une note payée doit porter sa pièce comptable — SAUF si une dépense du même
      # montant est déjà rapprochée d'un mouvement bancaire (le virement historique
      # a déjà été justifié à la main : on ne crée pas un doublon).
      if claim.paid? && claim.expense.nil? && !MileageNotionImport.already_reconciled?(hub, claim.amount_cents)
        expense = hub.expenses.create!(claim.build_expense_attributes(claim.paid_on || Date.current))
        claim.update_column(:expense_id, expense.id)
        expenses_created += 1
      end

      was_new ? created += 1 : updated += 1
    end

    puts "[mileage:import_notion] créées=#{created} mises à jour=#{updated} ignorées=#{skipped} dépenses générées=#{expenses_created}"
  end
end

# Helpers de l'import — extraits de la tâche pour rester testables et lisibles.
module MileageNotionImport
  module_function

  # Notion exporte des en-têtes accentués et variables selon la vue. On indexe la
  # ligne par en-tête « aplati » (sans accents, minuscule) pour rester tolérant.
  def normalize_row(row)
    flat = row.to_h.transform_keys { |k| flatten_header(k) }
    {
      email: pick(flat, %w[demandeur email emaildemandeur]),
      reference: pick(flat, %w[identifiant nom name reference]),
      kilometers: pick(flat, %w[kilometres km]).to_s.tr(",", ".").to_f.round,
      rate_cents: euros_to_cents(pick(flat, %w[tarif tarifkm])),
      period: pick(flat, %w[periode]).to_s.strip,
      paid: pick(flat, %w[statut status]).to_s.strip.downcase.start_with?("pay"),
      created_at: parse_time(pick(flat, %w[datedecreation createdtime created]))
    }
  end

  def flatten_header(header)
    header.to_s.unicode_normalize(:nfd).gsub(/\p{Mn}/, "").downcase.gsub(/[^a-z0-9]/, "")
  end

  def pick(flat, keys)
    keys.each { |key| return flat[key] if flat[key].present? }
    nil
  end

  def euros_to_cents(value)
    return nil if value.blank?
    cents = (BigDecimal(value.to_s.gsub(/[^\d,.-]/, "").tr(",", ".")) * 100).round
    cents.positive? ? cents : nil
  rescue ArgumentError
    nil
  end

  def parse_time(value)
    return nil if value.blank?
    Time.zone.parse(value.to_s)
  rescue ArgumentError
    nil
  end

  # L'email Notion identifie un User ; il doit être MEMBRE du hub (isolation).
  def find_user(hub, email)
    return nil if email.blank?
    hub.users.find_by("LOWER(users.email_address) = ?", email.to_s.strip.downcase)
  end

  # Une dépense de ce montant déjà rapprochée d'un mouvement bancaire ⇒ le
  # remboursement historique est déjà justifié, on ne régénère pas de pièce.
  def already_reconciled?(hub, amount_cents)
    Transaction.where(reconciled_document_type: "Expense")
               .where(reconciled_document_id: hub.expenses.where(total_incl_vat_cents: amount_cents).select(:id))
               .exists?
  end
end

# Reprise de l'HISTORIQUE COMPLET Notion (2026-10-20), avec le détail des pages.
#
#   bin/rails mileage:restore_from_notion                 # aperçu : ne change rien
#   CONFIRM=oui-importer bin/rails mileage:restore_from_notion
#
# Lit `db/reprises/notion_frais_km.json` : les 40 notes KM-1 → KM-41 de la DB
# Notion « Remboursements de frais kilométriques (DB Compta) », avec le CORPS de
# chaque page (le détail des trajets) dans `journey`. Le fichier est versionné :
# la tâche tourne telle quelle dans le conteneur de production.
#
# Règles :
#   • clé de reprise (hub, KM-n) : un rejeu met à jour, ne duplique jamais ;
#   • demandeur = membre du hub (par e-mail), sinon personne EXTERNE (nom + e-mail,
#     aucun compte créé) ;
#   • AUCUNE dépense n'est créée ici. 30 remboursements sont déjà dans les
#     comptes (« Remboursement frais km KM-37 (historique) ») : le fichier nomme
#     la dépense (`expense_id`), vérifiée au centime avant d'être reliée, et qui
#     reçoit le nom du demandeur si elle n'avait pas de fournisseur ;
#   • 9 notes ont été virées SANS pièce (KM-2 à 5, 19, 38 à 41) : elles arrivent
#     « approuvées », et c'est le rapprochement de leur virement (« Payer une
#     note km » sur le mouvement) qui les passe « payées » avec leur dépense ;
#   • les autres arrivent « payées », décision et paiement datés de Notion.
namespace :mileage do
  desc "Reprend l'historique Notion des frais km avec le détail des trajets (CONFIRM=oui-importer pour écrire)"
  task :restore_from_notion, %i[hub_slug] => :environment do |_t, args|
    hub = Hub.find_by!(slug: args[:hub_slug].presence || "semisto-wallonie")
    rows = JSON.parse(File.read(ENV["FICHIER"].presence || Rails.root.join("db/reprises/notion_frais_km.json")))
    write = ENV["CONFIRM"] == "oui-importer"
    puts "[mileage:restore_from_notion] hub=#{hub.slug} notes=#{rows.size} #{write ? 'ÉCRITURE' : 'APERÇU (CONFIRM=oui-importer pour écrire)'}"

    summary = Hash.new(0)
    ActiveRecord::Base.transaction do
      rows.each do |row|
        claim = MileageNotionImport.reprise!(hub, row)
        summary[claim.previously_new_record? ? :creees : :mises_a_jour] += 1
        summary[:reliees] += 1 if claim.expense_id
        puts format("  KM-%-3d %-28s %8s km  %10s  %s", claim.sequence_number, claim.requester_name.truncate(28),
                    claim.kilometers_label, format("%.2f €", claim.amount_euros),
                    claim.expense_id ? "dépense ##{claim.expense_id}" : "sans dépense (#{claim.status})")
      end
      raise ActiveRecord::Rollback unless write
    end

    puts "[mileage:restore_from_notion] créées=#{summary[:creees]} mises à jour=#{summary[:updates]} " \
         "reliées à une dépense=#{summary[:reliees]}#{write ? '' : ' — aperçu annulé, rien n’est écrit'}"
  end
end

module MileageNotionImport
  module_function

  def reprise!(hub, row)
    claim = hub.mileage_claims.find_or_initialize_by(sequence_number: row.fetch("sequence_number"))
    user = row["requester_email"].present? ? find_user(hub, row["requester_email"]) : nil
    raise ArgumentError, "KM-#{row['sequence_number']} : aucun membre du hub pour #{row['requester_email']}" if row["requester_email"].present? && user.nil?

    created = Time.zone.parse(row.fetch("created_at"))
    claim.assign_attributes(
      user: user,
      external_requester_name: user ? nil : row["external_requester_name"],
      external_requester_email: user ? nil : row["external_requester_email"],
      kilometers: BigDecimal(row.fetch("kilometers")),
      rate_cents: row.fetch("rate_cents"),
      period: row.fetch("period"),
      journey: row["journey"],
      # Une note déjà payée (son virement rapproché) ne redescend jamais au rejeu.
      status: claim.paid? ? "paid" : row.fetch("status")
    )
    claim.decided_at ||= created unless claim.submitted?
    claim.paid_on ||= created.to_date if claim.paid?
    claim.created_at = created if claim.new_record?
    claim.expense ||= hub.expenses.find(row["expense_id"]) if row["expense_id"]
    claim.save!
    if claim.expense && claim.expense.total_incl_vat_cents != claim.amount_cents
      raise ArgumentError, "KM-#{claim.sequence_number} : dépense ##{claim.expense_id} à #{claim.expense.total_incl_vat_cents} ≠ #{claim.amount_cents}"
    end
    # Les dépenses « (historique) » ont été saisies sans fournisseur : la note le connaît.
    claim.expense.update!(supplier: claim.requester_name) if claim.expense && claim.expense.supplier.blank?

    unless claim.amount_cents == row.fetch("amount_cents")
      raise ArgumentError, "KM-#{claim.sequence_number} : montant #{claim.amount_cents} ≠ Notion #{row['amount_cents']}"
    end
    claim
  end
end
