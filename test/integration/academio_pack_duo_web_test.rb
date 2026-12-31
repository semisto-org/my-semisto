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
  WEEK_PRICE = 98_000
  DEPOSIT      = 20_000
  DUO_PRICE     = 170_000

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
                                          price_cents: WEEK_PRICE, deposit_cents: DEPOSIT)).recordable
    @pack = Recording.compose!(bucket: @activity, creator: @user, parent: @list_rec,
      recordable: TrainingPack.new(name: "Pack duo", price_cents: DUO_PRICE, deposit_cents: 40_000)).recordable
    @pack.training_pack_items.create!(participant_category: @cat, quantity: 2)
    @token = @list.ensure_registration_token!

    register_alone("Jules Hautecoeur", "jules@example.com", payee: 10_000)   # acompte reçu
    register_alone("Valère Svensson", "valere@example.com")                   # rien reçu
    register_duo                                                            # Patricia + Octave, duo réglé
    register_alone("Cécile Wenders", "cecile@example.com")                     # rien reçu

    sign_in_as @user
    post switch_hub_path(@hub)
  end

  # ── LE RÉSUMÉ ET LES LIGNES ────────────────────────────────────────────────
  # Le résumé (attendu, encaissé, reste) et les états de paiement sont ceux de
  # l'écran React (api_my_academy_session_test) ; l'adresse v1 y mène. Les
  # montants, eux, se prouvent sur le modèle.

  test "la page v1 de la formation mène à l'écran React" do
    get participant_list_path(@list_rec)
    assert_redirected_to "/app/academy/sessions/#{@list_rec.id}"
  end

  test "la principale du duo est SOLDÉE, l'accompagnant est COUVERT PAR LE PACK" do
    assert_equal DUO_PRICE, patricia.expected_cents, "le siège n'est pas facturé en plus du pack"
    assert_equal DUO_PRICE, patricia.paid_cents
    assert_equal 0, olivier.expected_cents, "sa place est dans le pack de Patricia"
    assert_equal patricia.id, olivier.companion_of_participant_id
  end

  # ── LE BLOC PACKS ──────────────────────────────────────────────────────────

  test "un doublon d'inscription annulé ne vend pas le pack une seconde fois" do
    # Le doublon de PROD (participant 256, paiement #282 pending) : une seconde
    # inscription de la même personne, aujourd'hui annulée ET à la corbeille. La
    # spine refuse d'en créer un nouveau depuis #704 — d'où l'écriture directe :
    # ce qu'on reconstitue ici, c'est de la DONNÉE HÉRITÉE, pas un geste offert.
    duplicate = Participant.create!(contact: patricia.contact, participant_category: @cat,
                                  status: "cancelled", source: "form", pack_seat: true)
    Recording.new(bucket: @activity, creator: @user, parent: @list_rec, recordable: duplicate,
                  title: "Patricia Fischbach", status: "trashed").save!(validate: false)
    duplicate.reload # le lien participant → recording vient d'être posé hors de l'objet
    duplicate.registration_packs.create!(training_pack: @pack, quantity: 1)

    # …et l'attendu ne bouge pas d'un centime.
    assert_equal 464_000, Academio::ExpectedRevenue.new(@hub, [ @activity.id ]).total_cents
  end

  # ── LE BILAN DE L'ACTIVITÉ (mêmes règles, autre écran) ─────────────────────

  test "le bilan de l'activité attend 4 640 € et non 6 600 €" do
    report = Academio::ActivityFinancialReport.for(@activity)
    assert_equal 464_000, report.expected_cents
    assert_equal 180_000, report.inscriptions_cents
    assert_equal 284_000, report.outstanding_cents
    # Les lignes du tableau retombent sur le chiffre de tête (invariant #1017).
    assert_equal report.expected_cents, report.registration_rows.sum { |r| r[:expected_cents] }
  end

  # ── MY SEMISTO — l'accompagnant·e n'y voit plus une demande de paiement ────

  test "l'e-mail de confirmation d'un·e accompagnant·e ne réclame rien" do
    mail = AcademyMailer.registration_confirmation(olivier)
    text = mail.text_part.decoded
    html  = mail.html_part.decoded

    assert_includes text, "Ta place est comprise dans le pack de Patricia Fischbach"
    assert_includes html, "Patricia Fischbach"
    # Sur le commit de base, l'e-mail portait « Participation … — 980,00 € » et
    # « Montant total : 980,00 € » : une facture adressée à quelqu'un qui ne doit rien.
    assert_not_includes text, "980,00"
    assert_not_includes html, "980,00"
  end

  private

  def patricia = Participant.joins(:contact).find_by(contacts: { first_name: "Patricia" })
  def olivier = Participant.joins(:contact).find_by(contacts: { first_name: "Octave" })

  def register_alone(name, email, payee: nil)
    post public_inscription_path(@token), params: { participant: {
      contact_name: name, email: email, phone: "0470 12 34 56", terms: "1",
      pricing: "cat-#{@cat.id}", payment_type: "deposit"
    } }
    return if payee.nil?

    participant = Contact.find_by(email: email).participants.last
    participant.payments.last.update!(amount_cents: payee)
    participant.payments.last.mark_paid!
  end

  def register_duo
    post public_inscription_path(@token), params: { participant: {
      contact_name: "Patricia Fischbach", email: "patricia@example.com", phone: "0470 99 88 77", terms: "1",
      pricing: "pack-#{@pack.id}", companion_names: [ "Octave Maesens" ],
      companion_emails: [ "olivier@example.com" ], payment_type: "full"
    } }
    patricia.payments.last.mark_paid!
  end
end
