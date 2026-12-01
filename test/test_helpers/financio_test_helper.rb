# La lentille Finances (Phase 16) — un décor financier construit à la main,
# assez riche pour que CHAQUE écran ait quelque chose à dire, et assez petit
# pour que chaque chiffre attendu se calcule de tête dans le test qui l'affirme.
#
# Tout vit sur la structure par défaut du hub (Semisto ASBL dans les
# fixtures) ; Yggdrasil reste vide, exprès : c'est la structure « sans
# comptes » que la lentille doit annoncer comme telle (ISC-1511).
module FinancioTestHelper
  def financio_grant!(user, hub = @hub)
    InterfaceGrant.find_or_create_by!(user: user, interface: "financio", hub: hub)
  end

  # 2026-10-28 — l'écran Design Lab vit dans le Design Labs Dashboard
  # (onglet « Reporting », `conceptio_reporting_path`) : grant `conceptio`.
  def conceptio_grant!(user, hub = @hub)
    InterfaceGrant.find_or_create_by!(user: user, interface: "conceptio", hub: hub)
  end

  def financio_pole!(hub, key, label)
    hub.poles.find_or_create_by!(canonical_key: key) { |p| p.label = label; p.enabled = true; p.position = hub.poles.count }
  end

  def financio_timesheet!(project, user:, hours:, on:, billable: true, beyond: false, km: 0, phase: nil)
    sheet = Timesheet.new(user: user, hours: hours, worked_on: on, billable: billable, beyond_package: beyond,
                          kilometers: km, phase: phase, description: "Travail")
    Timesheet.compose_for!(project: project, creator: user, sheet: sheet)
    sheet
  end

  def financio_quote!(project, creator:, subtotal_cents:, status: "accepted", on: Date.current)
    quote = Quote.new(status: status, version: 1, legacy_subtotal_cents: subtotal_cents,
                      accepted_on: (on if status == "accepted"), sent_on: on, valid_until: on + 60, deposit_percent: 50)
    Recording.compose!(bucket: project, creator: creator, recordable: quote, title: "Devis #{project.name}")
    quote
  end

  # Le décor complet. Renvoie un hash des objets qu'un test veut viser.
  def build_financio_world!(hub, user)
    structure = Structure.default_for(hub)
    design = financio_pole!(hub, "design_lab", "Design Lab")
    academy = financio_pole!(hub, "academy", "Academy")
    today = Date.current

    bank = hub.cash_accounts.create!(name: "Triodos", kind: "bank", iban: "BE00 1234 5678 9012", structure: structure)
    bank.transactions.create!(date: today - 400, amount_cents: 2_000_000, counterpart: "Report à nouveau", status: "matched")
    (1..8).each do |i|
      bank.transactions.create!(date: today.beginning_of_month << i, amount_cents: 300_000, counterpart: "Client #{i}")
      bank.transactions.create!(date: (today.beginning_of_month << i) + 10, amount_cents: -250_000, counterpart: "Fournisseur #{i}")
    end
    bank.transactions.create!(date: today - 1, amount_cents: 120_000, counterpart: "Inscriptions cursus")

    received = hub.revenues.create!(name: "Formation d'automne", amount_excl_vat_cents: 500_000, vat_rate: "0", status: "received",
                                    payment_method: "bank_transfer", date: today.beginning_of_year + 30, pole: academy, category: "Formations", structure: structure)
    late = hub.revenues.create!(name: "Conférence Province", amount_excl_vat_cents: 100_000, vat_rate: "0", status: "confirmed",
                                payment_method: "bank_transfer", date: today - 100, pole: nil, category: "", structure: structure)

    paid = hub.expenses.create!(name: "Salle du week-end", amount_excl_vat_cents: 150_000, vat_rate: "0", status: "paid",
                                invoice_date: today.beginning_of_year + 40, category: "Hébergement", structure: structure)
    paid.pole_ids = [ academy.id ]
    common = hub.expenses.create!(name: "Assurance", amount_excl_vat_cents: 60_000, vat_rate: "0", status: "processing",
                                  invoice_date: today - 5, category: "Assurances", structure: structure)
    planned = hub.expenses.create!(name: "Stand au salon", amount_excl_vat_cents: 120_000, vat_rate: "0", status: "planned",
                                   payment_date: today.next_month.beginning_of_month + 5, structure: structure)

    project = Project.create!(hub: hub, name: "Chapelle", kind: "design", creator: user, access: "all_access",
                              pole: design, design_phase: "implementation", design_area_m2: 500)
    financio_quote!(project, creator: user, subtotal_cents: 1_840_000)
    hub.revenues.create!(name: "Acompte Chapelle", amount_excl_vat_cents: 920_000, vat_rate: "0", status: "received",
                         payment_method: "bank_transfer", date: today - 20, project: project, pole: design, category: "Design", structure: structure)
    plants = hub.expenses.create!(name: "Plants", amount_excl_vat_cents: 185_000, vat_rate: "0", status: "paid",
                                  invoice_date: today - 15, category: "Plants", structure: structure)
    plants.pole_ids = [ design.id ]
    plants.allocations.create!(project: project, amount_cents: 185_000)

    financio_timesheet!(project, user: user, hours: 8, on: today - 10, km: 120, phase: "Design")
    financio_timesheet!(project, user: user, hours: 2, on: today - 10, beyond: true, phase: "Design")
    financio_timesheet!(project, user: user, hours: 3, on: today - 9, billable: false, phase: "Offre")

    { structure: structure, design: design, academy: academy, bank: bank, received: received, late: late,
      paid: paid, common: common, planned: planned, project: project, plants: plants }
  end
end
