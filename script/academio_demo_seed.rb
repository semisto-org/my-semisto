# Monte, en DÉV, une saison de formation plausible — celle qu'une coordinatrice
# pilote au quotidien. Un état jugé sans données est un état non vérifié : deux
# cartes vides ne montrent ni le remplissage, ni les paiements en retard, ni les
# annulations. Ce script sème donc une saison entière par les MÊMES chemins que
# l'app (Recording.compose!, install_tool!), jamais par du SQL.
#
#   bin/rails runner script/academio_demo_seed.rb
#
# Idempotent : relancé, il retrouve ses objets par leur nom « [démo] » et
# complète ce qui manque au lieu d'empiler des doublons.

hub  = Hub.find_by(name: "Wallonie") || Hub.first
user = User.find_by(email_address: "m.brasseur@exemple.org") || User.first
abort "aucun hub / utilisateur en base" unless hub && user
Current.user ||= user
Current.hub ||= hub

# ── Référentiels ─────────────────────────────────────────────────────────
types = {
  cursus: hub.training_types.find_or_create_by!(name: "Cursus long [démo]") { |t| t.color = "#22C55E" },
  stage:  hub.training_types.find_or_create_by!(name: "Stage court [démo]") { |t| t.color = "#F59E0B" },
  visite: hub.training_types.find_or_create_by!(name: "Visite [démo]")      { |t| t.color = "#3B82F6" }
}
venues = {
  yvoir:    hub.training_locations.find_or_create_by!(name: "Les 4 Sources — Yvoir [démo]")        { |l| l.capacity = 24 },
  floreffe: hub.training_locations.find_or_create_by!(name: "Pépinière Semisto — Floreffe [démo]") { |l| l.capacity = 14 }
}

# Congés : Toussaint.
if hub.training_holidays.where(date: Date.new(2026, 10, 26)..Date.new(2026, 11, 1)).none?
  (Date.new(2026, 10, 26)..Date.new(2026, 11, 1)).each { |d| hub.training_holidays.create!(date: d, label: "Toussaint") }
end

# Carnet d'idées.
[ "Stage « sols vivants » avec analyse de terre",
  "Cycle greffe hiver — 3 samedis",
  "Portes ouvertes pépinière au printemps" ].each do |title|
  hub.idea_notes.find_or_create_by!(title: "#{title} [démo]")
end

# ── Une activité et son monde ────────────────────────────────────────────
FIRST_NAMES = %w[Claire Julien Aline Marc Sophie Nicolas Élodie Thomas Camille Hugo Léa Simon Anouk Bastien Manon Octave Zoé Rémi Inès Gaspard].freeze
NAMES    = %w[Dubois Lambert Martin Simon Dumont Leroy Fontaine Gérard Renard Colin Masson Picard Legrand Marchal Perrin Deville Claes Willems Peeters Janssens].freeze

def activity!(hub:, user:, name:, type:, location:, status:, starts_on:, ends_on: nil,
              price: nil, deposit: nil, max: 0, registration: "closed")
  a = Project.find_or_create_by!(hub: hub, name: name, kind: "academy") do |p|
    p.creator = user
    p.access = "all_access"
  end
  a.update!(training_type: type, training_location: location, academy_status: status,
            starts_on: starts_on, ends_on: ends_on || starts_on,
            price_cents: price.to_i * 100, deposit_cents: deposit.to_i * 100,
            vat_rate: 0, max_participants: max, registration_mode: registration)
  a
end

def sessions!(activity, user, sessions)
  schedule = (activity.tools.find_by(kind: "schedule") || activity.install_tool!(kind: "schedule", creator: user)).root_recording
  sessions.each do |title, starts_at, hours|
    next if schedule.children.active.where(recordable_type: "ScheduleEntry", title: title).exists?
    Recording.compose!(bucket: activity, creator: user, parent: schedule,
                       recordable: ScheduleEntry.new(starts_at: starts_at, ends_at: starts_at + hours.hours,
                                                     location: activity.training_location&.name),
                       title: title)
  end
end

# plan : chaque entrée = [statut, index_catégorie, part_payée_du_dû, kind]
def enroll!(activity, user, hub, categories, plan)
  list = activity.participant_list_root(creator: user)
  cats = categories.map do |label, price, deposit, quota|
    existing = list.children.active.where(recordable_type: "ParticipantCategory")
                   .includes(:recordable).detect { |r| r.recordable.label == label }
    next existing.recordable if existing
    Recording.compose!(bucket: activity, creator: user, parent: list,
                       recordable: ParticipantCategory.new(label: label, price_cents: price * 100,
                                                           deposit_cents: deposit.to_i * 100, quota: quota),
                       title: label).recordable
  end

  existing_contact_ids = Participant.where(id: list.children.active.where(recordable_type: "Participant").select(:recordable_id)).pluck(:contact_id).to_set

  plan.each_with_index do |(status, cat_i, pay_fraction, kind), i|
    seed_i = (activity.id + i) % FIRST_NAMES.size
    first, last = FIRST_NAMES[seed_i], NAMES[(seed_i + i) % NAMES.size]
    email = "#{first.downcase.tr('éèëî', 'eeei')}.#{last.downcase}.demo#{i}@example.org"
    contact = hub.contacts.people.find_or_initialize_by(email: email)
    contact.assign_attributes(kind: "person", first_name: first, last_name: last)
    contact.save!
    next if existing_contact_ids.include?(contact.id)
    participant = Participant.new(contact: contact, participant_category: cats[cat_i],
                                  status: status, source: i.even? ? "form" : "manual",
                                  carpooling: (i % 5).zero? ? "offering" : "none",
                                  departure_city: (i % 5).zero? ? "Namur" : "",
                                  photo_consent: i % 3 != 0)
    rec = Recording.compose!(bucket: activity, creator: user, parent: list,
                             recordable: participant, title: contact.display_name)
    rec.record_event!(actor: user, action: "registered")
    due = participant.expected_cents
    paid = (due * pay_fraction).round
    if paid.positive?
      participant.payments.create!(amount_cents: paid, status: "paid", kind: kind,
                                   paid_at: Time.current - (i + 2).days)
    end
    # Le solde en attente est ce qui RESTE dû : l'arrondi peut tout couvrir
    # (un petit tarif × 0,6 → payé en entier), et un paiement de 0 € est refusé
    # par le modèle (`greater_than: 0`), ce qui faisait tomber le script.
    rest = due - paid
    if pay_fraction.positive? && rest.positive?
      participant.payments.create!(amount_cents: rest, status: "pending", kind: "balance")
    end
  end
  list
end

# 1. Le cursus — le vaisseau amiral, rempli aux 3/4, paiements dans tous les états.
cursus = activity!(hub: hub, user: user, name: "Cursus jardin-forêt 2026-2027 [démo]",
                   type: types[:cursus], location: venues[:yvoir], status: "confirmed",
                   starts_on: Date.new(2026, 9, 19), ends_on: Date.new(2027, 6, 20),
                   price: 1490, deposit: 400, max: 20, registration: "open")
cursus.update!(coordinator_note: "Relancer les acomptes avant le 5/09. Prévoir la liste covoiturage au 1er week-end.",
               checklist: "Réserver la salle\nEnvoyer le programme détaillé\nCommander les manuels\nPréparer les badges")
sessions!(cursus, user, [
  [ "Week-end 1 — Observer & concevoir", Time.zone.local(2026, 9, 19, 9), 8 ],
  [ "Week-end 2 — Le sol vivant",        Time.zone.local(2026, 10, 17, 9), 8 ],
  [ "Week-end 3 — Plantation d'automne", Time.zone.local(2026, 11, 21, 9), 8 ]
])
enroll!(cursus, user, hub,
        [ [ "Standard", 1490, 400, nil ], [ "Solidaire", 990, 250, 6 ], [ "Soutien", 1990, 400, nil ] ],
        [ [ "confirmed", 0, 1.0,  "full" ],    [ "confirmed", 0, 0.27, "deposit" ],
          [ "confirmed", 1, 1.0,  "full" ],    [ "confirmed", 0, 0.27, "deposit" ],
          [ "confirmed", 2, 0.2,  "deposit" ], [ "confirmed", 0, 0.0,  "deposit" ],
          [ "registered", 0, 0.27, "deposit" ], [ "registered", 1, 0.0, "deposit" ],
          [ "registered", 0, 0.0,  "deposit" ], [ "confirmed", 0, 1.0, "full" ],
          [ "confirmed", 1, 0.25,  "deposit" ], [ "registered", 0, 0.0, "deposit" ],
          [ "confirmed", 0, 1.0,   "full" ],   [ "registered", 2, 0.0, "deposit" ],
          [ "waitlist", 0, 0.0, "deposit" ],   [ "cancelled", 0, 0.27, "deposit" ] ])

# 2. Stage greffe — bientôt, à moitié plein.
registry = activity!(hub: hub, user: user, name: "Initiation à la greffe [démo]",
                   type: types[:stage], location: venues[:floreffe], status: "planned",
                   starts_on: Date.new(2026, 10, 3), price: 95, max: 12, registration: "open")
sessions!(registry, user, [ [ "Journée greffe", Time.zone.local(2026, 10, 3, 9, 30), 7 ] ])
enroll!(registry, user, hub, [ [ "Standard", 95, 0, nil ] ],
        [ [ "confirmed", 0, 1.0, "full" ], [ "confirmed", 0, 1.0, "full" ],
          [ "registered", 0, 0.0, "full" ], [ "registered", 0, 0.0, "full" ],
          [ "confirmed", 0, 1.0, "full" ], [ "registered", 0, 0.0, "full" ] ])

# 3. Taille des fruitiers — COMPLET, avec liste d'attente.
size = activity!(hub: hub, user: user, name: "Taille des fruitiers [démo]",
                   type: types[:stage], location: venues[:yvoir], status: "confirmed",
                   starts_on: Date.new(2026, 11, 14), price: 85, max: 10)
sessions!(size, user, [ [ "Journée taille", Time.zone.local(2026, 11, 14, 9), 7 ] ])
enroll!(size, user, hub, [ [ "Standard", 85, 0, nil ] ],
        Array.new(10) { [ "confirmed", 0, 1.0, "full" ] } +
        [ [ "waitlist", 0, 0.0, "full" ], [ "waitlist", 0, 0.0, "full" ] ])

# 4. Visite du site — gratuite, sans plafond.
visit = activity!(hub: hub, user: user, name: "Visite guidée des 4 Sources [démo]",
                   type: types[:visite], location: venues[:yvoir], status: "planned",
                   starts_on: Date.new(2026, 9, 12), max: 0, registration: "open")
sessions!(visit, user, [ [ "Visite de septembre", Time.zone.local(2026, 9, 12, 14), 2 ] ])
enroll!(visit, user, hub, [ [ "Gratuit", 0, 0, nil ] ],
        Array.new(4) { [ "registered", 0, 0.0, "full" ] })

# 5. Une activité passée (faite) — pour la zone repliée + le bilan.
walk = activity!(hub: hub, user: user, name: "Balade plantes sauvages comestibles [démo]",
                   type: types[:visite], location: venues[:yvoir], status: "done",
                   starts_on: Date.new(2026, 6, 6), price: 15, max: 15)
sessions!(walk, user, [ [ "Balade de juin", Time.zone.local(2026, 6, 6, 10), 3 ] ])
enroll!(walk, user, hub, [ [ "Standard", 15, 0, nil ] ],
        Array.new(9) { [ "confirmed", 0, 1.0, "full" ] })

# 6. Une annulée — le cas remboursement.
celebration = activity!(hub: hub, user: user, name: "Fête des semences [démo]",
                 type: types[:visite], location: venues[:floreffe], status: "cancelled",
                 starts_on: Date.new(2026, 10, 25), price: 10, max: 30)
enroll!(celebration, user, hub, [ [ "Standard", 10, 0, nil ] ],
        [ [ "cancelled", 0, 1.0, "full" ], [ "cancelled", 0, 0.0, "full" ], [ "cancelled", 0, 0.0, "full" ] ])

puts "OK — activités [démo] : #{Project.where(kind: 'academy').where('name LIKE ?', '%[démo]%').count}"
