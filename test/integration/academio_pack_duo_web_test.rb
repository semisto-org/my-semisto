require "test_helper"

# #1076 — LA CONTRE-ÉPREUVE, avec les chiffres de « Focus sur mon jardin-forêt
# 03/2027 » (projet 123, /participant_lists/5099), relevés en prod le 3 septembre
# 2026. Le scénario est construit PAR LE FORMULAIRE PUBLIC — c'est lui qui fabrique
# l'état fautif : il donne à l'inscrit·e principal·e d'un pack la catégorie du
# premier siège du pack, et l'accompagnant·e reçoit sa propre catégorie sans pack
# ni paiement.
#
# Sur le commit de base, l'écran affichait :
#   attendus 6 600 € (au lieu de 4 640), reste 4 800 € (au lieu de 2 840),
#   « 5 inscriptions n'ont pas soldé », Patricia « 1 700 € / 2 680 € »,
#   Octave « Rien reçu », et « 2 sélections · 3 400 € » sur le pack duo.
class AcademioPackDuoWebTest < ActionDispatch::IntegrationTest
  PRIX_SEMAINE = 98_000
  ACOMPTE      = 20_000
  PRIX_DUO     = 170_000

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @activity = Project.create!(hub: @hub, name: "Focus sur mon jardin-forêt 03/2027", kind: "academy",
      registration_mode: "open", academy_status: "confirmed", creator: @user)
    @activity.project_memberships.create!(user: @user)
    @list_rec = @activity.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    @list = @list_rec.recordable
    @cat = Recording.compose!(bucket: @activity, creator: @user, parent: @list_rec,
      recordable: ParticipantCategory.new(label: "Participation à la semaine « Focus »",
                                          price_cents: PRIX_SEMAINE, deposit_cents: ACOMPTE)).recordable
    @pack = Recording.compose!(bucket: @activity, creator: @user, parent: @list_rec,
      recordable: TrainingPack.new(name: "Pack duo", price_cents: PRIX_DUO, deposit_cents: 40_000)).recordable
    @pack.training_pack_items.create!(participant_category: @cat, quantity: 2)
    @token = @list.ensure_registration_token!

    inscrire_seul("Jules Hautecoeur", "jules@example.com", payee: 10_000)   # acompte reçu
    inscrire_seul("Valère Svensson", "valere@example.com")                   # rien reçu
    inscrire_duo                                                            # Patricia + Octave, duo réglé
    inscrire_seul("Cécile Wenders", "cecile@example.com")                     # rien reçu

    sign_in_as @user
    post switch_hub_path(@hub)
  end

  # ── LES TROIS MONTANTS DU RÉSUMÉ ───────────────────────────────────────────

  test "le résumé compte 4 640 € attendus, 1 800 € encaissés, 2 840 € de reste" do
    get participant_list_path(@list_rec)
    assert_response :success

    # 3 × 980 € (Jules, Valère, Cécile) + 1 700 € (le duo) — le siège de Patricia est
    # DANS le duo, celui d'Octave aussi. Sur le commit de base : 6 600 €.
    assert_select "[data-testid=plist-summary]" do
      assert_select "[data-testid=summary-collected]", text: /1\s*800,00/
      assert_select "[data-testid=summary-outstanding]", text: /2\s*840,00/
    end
    assert_match CGI.escapeHTML(I18n.t("academio.plist.summary_expected", expected: "4 640,00 €")), response.body
  end

  test "le libellé du reste distingue l'acompte reçu du rien reçu" do
    get participant_list_path(@list_rec)
    # Sur le commit de base : « 5 inscriptions n'ont pas soldé » — Patricia, qui a tout
    # payé, et Octave, dont la place est payée, étaient accusés avec les autres.
    assert_select "[data-testid=activity-outstanding]", text: "1 acompte reçu · 2 sans paiement"
  end

  # ── LES LIGNES ─────────────────────────────────────────────────────────────

  test "la principale du duo est SOLDÉE, l'accompagnant est COUVERT PAR LE PACK" do
    get participant_list_path(@list_rec)

    assert_equal PRIX_DUO, patricia.expected_cents, "le siège n'est pas facturé en plus du pack"
    assert_equal PRIX_DUO, patricia.paid_cents
    assert_equal 0, olivier.expected_cents, "sa place est dans le pack de Patricia"
    assert_equal patricia.id, olivier.companion_of_participant_id

    assert_select "[data-testid=payment-state]", text: I18n.t("academio.plist.payment_state.settled")
    assert_select "[data-testid=payment-state]",
      text: I18n.t("academio.plist.payment_state.covered", name: "Patricia Fischbach")
    # Personne n'est « Rien reçu » à tort : il en reste exactement deux (Valère, Cécile).
    assert_select "[data-testid=payment-state]", text: /\A#{I18n.t("academio.plist.payment_state.unpaid")}/, count: 2
  end

  # ── LE BLOC PACKS ──────────────────────────────────────────────────────────

  test "un doublon d'inscription annulé ne vend pas le pack une seconde fois" do
    # Le doublon de PROD (participant 256, paiement #282 pending) : une seconde
    # inscription de la même personne, aujourd'hui annulée ET à la corbeille. La
    # spine refuse d'en créer un nouveau depuis #704 — d'où l'écriture directe :
    # ce qu'on reconstitue ici, c'est de la DONNÉE HÉRITÉE, pas un geste offert.
    doublon = Participant.create!(contact: patricia.contact, participant_category: @cat,
                                  status: "cancelled", source: "form", pack_seat: true)
    Recording.new(bucket: @activity, creator: @user, parent: @list_rec, recordable: doublon,
                  title: "Patricia Fischbach", status: "trashed").save!(validate: false)
    doublon.reload # le lien participant → recording vient d'être posé hors de l'objet
    doublon.registration_packs.create!(training_pack: @pack, quantity: 1)

    get edit_project_training_path(@activity)
    assert_select "[data-testid=activity-packs]" do
      assert_select "[data-testid=pack-selection]", count: 1
      assert_select "[data-testid=pack-revenue]", text: /1\s*700,00/
    end
    assert_match CGI.escapeHTML(I18n.t("training.packs.sales", count: 1)), response.body
    # …et l'attendu ne bouge pas d'un centime.
    assert_equal 464_000, Academio::ExpectedRevenue.new(@hub, [ @activity.id ]).total_cents
  end

  # ── LE BILAN DE L'ACTIVITÉ (mêmes règles, autre écran) ─────────────────────

  test "le bilan de l'activité attend 4 640 € et non 6 600 €" do
    rapport = Academio::ActivityFinancialReport.for(@activity)
    assert_equal 464_000, rapport.expected_cents
    assert_equal 180_000, rapport.inscriptions_cents
    assert_equal 284_000, rapport.outstanding_cents
    # Les lignes du tableau retombent sur le chiffre de tête (invariant #1017).
    assert_equal rapport.expected_cents, rapport.registration_rows.sum { |r| r[:expected_cents] }
  end

  # ── MY SEMISTO — l'accompagnant·e n'y voit plus une demande de paiement ────

  test "l'e-mail de confirmation d'un·e accompagnant·e ne réclame rien" do
    mail = AcademyMailer.registration_confirmation(olivier)
    texte = mail.text_part.decoded
    html  = mail.html_part.decoded

    assert_includes texte, "Ta place est comprise dans le pack de Patricia Fischbach"
    assert_includes html, "Patricia Fischbach"
    # Sur le commit de base, l'e-mail portait « Participation … — 980,00 € » et
    # « Montant total : 980,00 € » : une facture adressée à quelqu'un qui ne doit rien.
    assert_not_includes texte, "980,00"
    assert_not_includes html, "980,00"
  end

  private

  def patricia = Participant.joins(:contact).find_by(contacts: { first_name: "Patricia" })
  def olivier = Participant.joins(:contact).find_by(contacts: { first_name: "Octave" })

  def inscrire_seul(nom, email, payee: nil)
    post public_inscription_path(@token), params: { participant: {
      contact_name: nom, email: email, phone: "0470 12 34 56", terms: "1",
      pricing: "cat-#{@cat.id}", payment_type: "deposit"
    } }
    return if payee.nil?

    participant = Contact.find_by(email: email).participants.last
    participant.payments.last.update!(amount_cents: payee)
    participant.payments.last.mark_paid!
  end

  def inscrire_duo
    post public_inscription_path(@token), params: { participant: {
      contact_name: "Patricia Fischbach", email: "patricia@example.com", phone: "0470 99 88 77", terms: "1",
      pricing: "pack-#{@pack.id}", companion_names: [ "Octave Maesens" ],
      companion_emails: [ "olivier@example.com" ], payment_type: "full"
    } }
    patricia.payments.last.mark_paid!
  end
end
