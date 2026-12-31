# Recettes (2026-10-21) — chaque recette encaissée par Stripe est attachée à la
# personne qui a payé : la colonne Client la nomme, la recherche la trouve, et
# une facture émise pour un professionnel se rattache sans deviner. Remplace
# `administratio:clients_inscriptions` (2026-10-20), qui ne couvrait que les
# inscriptions dont le contact existait déjà.
#
#   bin/rails administratio:stripe_customers                       # SIMULATION — n'écrit rien
#   CONFIRM=oui-relier bin/rails administratio:stripe_customers    # écrit
#
# Deux sources, rien d'heuristique sur le nom :
#   1. le mouvement Stripe rapproché de la recette porte « [stripe-payment:<id>] » :
#      le paiement donne l'inscrit (son contact) ou le membre qui cotise (son
#      e-mail) — contact retrouvé par e-mail, adresses secondaires comprises,
#      ou créé ;
#   2. les recettes reprises de l'ancienne app, « Inscription Stripe · … — e-mail » :
#      l'e-mail du libellé, retrouvé ou créé. Quand l'ancienne app l'a coupé
#      (libellé tronqué à 120 caractères), on ne relie que si UN SEUL contact du
#      hub commence par ce morceau — sinon la recette est listée « à la main ».
# Seul `contact_id` change, et seulement s'il est vide. L'écriture passe par
# `update!`, donc chaque recette garde la ligne « modification » à son historique.
namespace :administratio do
  desc "Attache au contact qui a payé les recettes Stripe sans client (simulation ; CONFIRM=oui-relier pour écrire)"
  task stripe_customers: :environment do
    write = ENV["CONFIRM"] == "oui-relier"
    puts "[administratio:stripe_customers] #{write ? 'ÉCRITURE' : 'SIMULATION (rien n’est écrit)'}"
    puts

    # [recette, contact existant ou nil, { email:, nom:, member: } pour le créer]
    plan = []
    by_hand = []

    Transaction.where(reconciled_document_type: "Revenue").where("memo LIKE ?", "%[stripe-payment:%").find_each do |tx|
      payment_id = tx.memo[/\[stripe-payment:(\d+)\]/, 1] or next
      revenue = Revenue.find_by(id: tx.reconciled_document_id, contact_id: nil) or next
      payment = Payment.find_by(id: payment_id) or next
      existing = StripeLedger.existing_payer_contact(payment, revenue.hub)
      pay = StripeLedger.pay(payment)
      if existing || pay[:email].present?
        plan << [ revenue, existing, pay ]
      else
        by_hand << [ revenue, "paiement ##{payment.id} sans e-mail" ]
      end
    end

    Revenue.where(contact_id: nil).where("name LIKE ?", "Inscription Stripe · %").find_each do |revenue|
      chunk = revenue.name.split(" — ").last.to_s.strip.downcase
      next unless chunk.include?("@")

      if revenue.name.length < 120 && chunk.match?(/\A[^@\s]+@[^@\s]+\.[a-z]{2,}\z/)
        existing = StripeLedger.contact_by_email(revenue.hub, email: chunk)
        plan << [ revenue, existing, { email: chunk } ]
      else
        candidates = revenue.hub.contacts.people.where("LOWER(contacts.email) LIKE ?", "#{Contact.sanitize_sql_like(chunk)}%").to_a
        if candidates.size == 1
          plan << [ revenue, candidates.first, {} ]
        else
          by_hand << [ revenue, "e-mail coupé « #{chunk}… » : #{candidates.size} contact(s) possible(s)" ]
        end
      end
    end

    plan.sort_by! { |r, _, _| r.id }
    plan.each do |r, c, p|
      target = c ? "#{c.civil_name}  (existant)" : "#{[ p[:name].presence, "<#{p[:email]}>" ].compact.join(' ')}  (à créer)"
      puts format("  %-12s %s  %s  →  %s", r.piece_reference || "R#{r.id}", r.date || "—", r.name.truncate(70), target)
    end
    puts
    puts "#{plan.size} recette(s) à relier, dont #{plan.count { |_, c, _| c.nil? }} contact(s) à créer"
    if by_hand.any?
      puts
      puts "#{by_hand.size} recette(s) à relier à la main :"
      by_hand.each { |r, reason| puts format("  %-12s %s  %s  — %s", r.piece_reference || "R#{r.id}", r.date || "—", r.name.truncate(70), reason) }
    end

    if write
      done = plan.count do |r, c, p|
        # Un même e-mail peut revenir plusieurs fois : le contact créé pour la
        # première recette est retrouvé pour les suivantes.
        contact = c || StripeLedger.contact_by_email(r.hub, email: p[:email], member: p[:member]) ||
                  StripeLedger.create_contact(r.hub, **p)
        next false unless contact

        r.update!(contact: contact)
      rescue ActiveRecord::ActiveRecordError => e
        puts "  ✗ #{r.piece_reference || "R#{r.id}"} : #{e.message}"
        false
      end
      puts "→ #{done} reliée(s)."
    else
      puts "→ relire la liste, puis : CONFIRM=oui-relier bin/rails administratio:stripe_customers"
    end
  end
end
