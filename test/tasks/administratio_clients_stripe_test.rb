require "test_helper"
require "rake"

# 2026-10-21 — `administratio:clients_stripe` attache au contact qui a payé les
# recettes Stripe restées sans client : via le mouvement rapproché
# (« [stripe-payment:<id>] »), ou via l'e-mail que porte le libellé des recettes
# reprises de l'ancienne app. Simulation par défaut.
class AdministratioClientsStripeTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    Rails.application.load_tasks unless Rake::Task.task_defined?("administratio:clients_stripe")
    @contact = @hub.contacts.create!(kind: "person", first_name: "Léa", last_name: "Dubois", email: "lea@example.com")
    participant = Participant.create!(contact: @contact, status: "registered", source: "manual")
    payment = participant.payments.create!(amount_cents: 20000, status: "pending", stripe_payment_intent_id: "pi_reprise")
    payment.mark_paid!
    @inscription = StripeLedger.account_for(@hub).transactions.order(:id).last.reconciled_document
    @inscription.update_columns(contact_id: nil) # l'état d'avant le correctif
  end

  def run_task(confirm: nil)
    task = Rake::Task["administratio:clients_stripe"]
    task.reenable
    ENV["CONFIRM"] = confirm
    capture_io { task.invoke }.first
  ensure
    ENV.delete("CONFIRM")
  end

  def ancienne_recette(nom)
    @hub.revenues.create!(name: nom, category: "Formations", amount_excl_vat_cents: 17000, vat_rate: "exempt",
      payment_method: "bank_card", status: "received", date: Date.new(2026, 6, 4), received_at: Date.new(2026, 6, 4))
  end

  test "simulation : liste la recette et la personne, n'écrit rien" do
    sortie = run_task
    assert_match(/#{@inscription.piece_reference}.*→  Léa Dubois  \(existant\)/, sortie)
    assert_match(/1 recette\(s\) à relier, dont 0 contact\(s\) à créer/, sortie)
    assert_nil @inscription.reload.contact_id
  end

  test "écriture : relie la recette, journalise, et un second passage ne trouve plus rien" do
    run_task(confirm: "oui-relier")
    assert_equal @contact, @inscription.reload.contact
    assert @inscription.journal_events.any? { |e| e.action == "updated" }
    assert_match(/0 recette\(s\) à relier/, run_task)
  end

  test "recette reprise de l'ancienne app : l'e-mail du libellé retrouve le contact, ou le crée une seule fois" do
    connue = ancienne_recette("Inscription Stripe · Taille fruitière (Ticket) — LEA@example.com")
    neuve1 = ancienne_recette("Inscription Stripe · Forêt et résilience (Ticket) — hugo@example.com")
    neuve2 = ancienne_recette("Inscription Stripe · Création d'une Mare (Ticket) — hugo@example.com")

    sortie = run_task
    assert_match(/<hugo@example.com>  \(à créer\)/, sortie)
    assert_match(/4 recette\(s\) à relier, dont 2 contact\(s\) à créer/, sortie)

    assert_difference -> { @hub.contacts.count } => 1 do
      run_task(confirm: "oui-relier")
    end
    assert_equal @contact, connue.reload.contact
    assert_equal "hugo@example.com", neuve1.reload.contact.email
    assert_equal neuve1.contact, neuve2.reload.contact
  end

  test "e-mail coupé par l'ancienne app : relié seulement si un seul contact commence ainsi" do
    # Libellé coupé à 120 caractères, comme l'import : l'e-mail n'en garde que le début.
    tronque = ->(debut) { "Inscription Stripe · #{"Journée découverte ".ljust(120 - 33 - debut.size, ".")} (Ticket) — #{debut}" }
    unique = ancienne_recette(tronque.("lea@exa"))
    @hub.contacts.create!(kind: "person", first_name: "Info", email: "info@resilience-paysanne.exemple.be")
    @hub.contacts.create!(kind: "person", first_name: "Info", email: "info@resilience-pays.exemple.org")
    ambigue = ancienne_recette(tronque.("info@resilience-pa"))
    assert_equal [ 120, 120 ], [ unique.name.length, ambigue.name.length ]

    sortie = run_task(confirm: "oui-relier")
    assert_equal @contact, unique.reload.contact
    assert_nil ambigue.reload.contact
    assert_match(/1 recette\(s\) à relier à la main/, sortie)
    assert_match(/2 contact\(s\) possible\(s\)/, sortie)
  end
end
