require "test_helper"

# v2 : la page d'une session Academy, onglet « Inscrit·es »
# (`GET /api/v1/my/academy/sessions/:id`), pour l'écran React
# `/app/academy/sessions/:id`. Les mêmes lectures que l'écran v1
# `/participant_lists/:id`, la même garde (l'outil Formation : membre du
# projet, sans grant `academio`), et rien d'une autre session ni d'un autre hub.
class ApiMyAcademySessionTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @moi = users(:one)
    @autre = users(:two)
    @session = session!("Concevoir sa forêt comestible")
    @liste = @session.training_root
    @base = tarif!(@liste, "Participation", 30_000, acompte: 10_000)
    sign_in_as @moi
    post switch_hub_path(@hub)
  end

  def session!(nom, hub: @hub, membre: @moi, kind: "academy", access: "invite_only")
    projet = Project.create!(hub: hub, name: nom, kind: kind, academy_status: "planned",
                             registration_mode: "closed", creator: @moi, access: access, max_participants: 8)
    projet.project_memberships.create!(user: membre)
    projet.install_tool!(kind: "participant_list", name: "Formation", creator: @moi) if projet.tools.find_by(kind: "participant_list").nil?
    projet
  end

  def tarif!(liste, libelle, prix, acompte: nil, quota: nil)
    Recording.compose!(bucket: liste.bucket, creator: @moi, parent: liste,
                       recordable: ParticipantCategory.new(label: libelle, price_cents: prix, deposit_cents: acompte.to_i, quota: quota), title: libelle)
  end

  def inscrire!(prenom, statut, paye: 0, tarif: @base, liste: @liste, il_y_a: 0, **attrs)
    contact = liste.bucket.hub.contacts.create!(kind: "person", first_name: prenom, last_name: "Exemple", email: "#{prenom.downcase}@exemple.org")
    rec = Recording.compose!(bucket: liste.bucket, creator: @moi, parent: liste,
                             recordable: Participant.new(contact: contact, status: statut, source: "manual",
                                                         participant_category_id: tarif.recordable_id, **attrs),
                             title: prenom)
    rec.recordable.update_columns(created_at: il_y_a.days.ago) if il_y_a.positive?
    Payment.create!(participant: rec.recordable, kind: "deposit", amount_cents: paye, status: "paid", paid_at: Time.current) if paye.positive?
    rec
  end

  def seance!(debut, fin = debut)
    Recording.compose!(bucket: @session, creator: @moi,
                       recordable: ScheduleEntry.new(starts_at: debut.in_time_zone.change(hour: 9),
                                                     ends_at: fin.in_time_zone.change(hour: 17)))
  end

  def lire(id = @liste.id, headers: {})
    get "/api/v1/my/academy/sessions/#{id}", headers: headers
    assert_response :success
    JSON.parse(response.body).fetch("academy_session")
  end

  def auth_for(user, scopes)
    token = ApiToken.create!(user: user, hub: @hub, name: "test", scopes: scopes)
    { "Authorization" => "Bearer #{token.raw_token}" }
  end

  test "les inscriptions groupées comme la v1 : le vivant, à traiter, la liste d'attente, les annulées" do
    alice = inscrire!("Alice", "confirmed", paye: 30_000)
    bruno = inscrire!("Bruno", "registered", paye: 10_000)
    carla = inscrire!("Carla", "registered", il_y_a: 40)
    dora = inscrire!("Dora", "waitlist")
    emile = inscrire!("Emile", "cancelled", paye: 10_000)

    s = lire
    assert_equal [ alice.id, bruno.id ], s["inscriptions"].map { |l| l["id"] }, "confirmées puis inscrites"
    assert_equal [ carla.id ], s["a_traiter"].map { |l| l["id"] }, "rien reçu depuis plus de 30 jours"
    assert_equal [ dora.id ], s["liste_attente"].map { |l| l["id"] }
    assert_equal [ emile.id ], s["annulees"].map { |l| l["id"] }
    assert_equal 30, s["jours_a_traiter"]

    etats = (s["inscriptions"] + s["a_traiter"] + s["annulees"]).to_h { |l| [ l["id"], l.dig("paiement", "etat") ] }
    assert_equal({ alice.id => "settled", bruno.id => "partial", carla.id => "unpaid", emile.id => "refund_due" }, etats)
    assert_equal "Alice EXEMPLE", s["inscriptions"].first["nom"], "le nom comme la v1 (`display_name`)"
    assert_equal "Acompte reçu", s["inscriptions"].last.dig("paiement", "libelle")
    assert_equal 40, s["a_traiter"].first.dig("paiement", "attente_jours")
    assert s["a_traiter"].first.dig("paiement", "place_liberee"), "plus de 24 h sans acompte : la place est rendue"
    assert_equal "Confirmé", s["inscriptions"].first["statut_libelle"]

    r = s["resume"]
    assert_equal 5, r["inscriptions"]
    assert_equal [ 1, 2, 1 ], r.values_at("confirmees", "a_confirmer", "liste_attente")
    assert_equal 40_000, r["encaisse_cents"], "le vivant seulement : l'annulée remboursable ne compte pas"
    assert_equal 90_000, r["attendu_cents"]
    assert_equal [ 50_000, 1, 1 ], r.values_at("reste_cents", "reste_partiel", "reste_sans_paiement")

    assert_equal({ "prises" => 2, "capacite" => 8, "libres" => 6, "en_attente_acompte" => 1 }, s["places"])
    assert_equal [ 30_000, 10_000, 0 ], s["prix"].values_at("base_cents", "acompte_cents", "autres_tarifs")
  end

  test "la ligne : covoiturage, photos, coordonnées, code promo, réponse, échéancier ; le tarif seulement s'il distingue" do
    promo = @hub.promo_codes.create!(code: "AMIS10", discount_kind: "price", amount_cents: 27_000, activity_ids: [ @session.id ])
    fatou = inscrire!("Fatou", "registered", paye: 10_000, carpooling: "offering", departure_city: "Namur", photo_consent: true,
                      promo_code: promo, discount_cents: 3_000, registration_question: "Ton jardin ?", registration_answer: "Un verger")
    plan = PaymentPlan.create!(participant: fatou.recordable)
    plan.payment_installments.create!(label: "Acompte", due_on: Date.current - 3, amount_cents: 10_000)
    plan.payment_installments.create!(label: "Solde", due_on: Date.current + 30, amount_cents: 17_000)

    l = lire["inscriptions"].first
    assert_equal({ "cle" => "offering", "libelle" => "Propose une place", "depart" => "Namur" }, l["covoiturage"])
    assert l["photos"]
    assert_not l["photo_refused"]
    assert_equal "fatou@exemple.org", l["email"]
    assert_equal({ "code" => "AMIS10", "remise_cents" => 3_000, "avant_cents" => 30_000 }, l["promo"])
    assert_equal [ "Ton jardin ?", "Un verger" ], l.values_at("question", "reponse")
    assert_nil l["tarif"], "un seul tarif dans la liste : il ne distingue personne"
    assert_equal 27_000, l.dig("paiement", "du_cents")
    assert_equal [ "paid", "upcoming" ], l.dig("echeancier", "echeances").map { |e| e["etat"] }
    assert_equal 17_000, l.dig("echeancier", "reste_cents")
    assert_match %r{\A/app/academy/sessions/\d+/registrations/\d+\z}, l["fiche"]

    fatou.recordable.update!(photo_consent: false)
    assert_not lire["inscriptions"].first["photo_refused"], "saisie à la main : la question n'a pas été posée"
    fatou.recordable.update!(source: "form")
    assert lire["inscriptions"].first["photo_refused"]

    enfant = tarif!(@liste, "Enfant", 5_000)
    inscrire!("Gaston", "registered", tarif: enfant)
    assert_equal [ "Participation", "Enfant" ], lire["inscriptions"].map { |x| x["tarif"] }
  end

  test "l'en-tête et ses onglets : Aperçu et Inscrit·es en v2, le reste en v1, Réglages pour qui écrit" do
    s = lire
    assert_equal "Concevoir sa forêt comestible", s.dig("session", "nom")
    assert_equal "preparing", s.dig("session", "parcours", "cle")
    assert_equal false, s["lecture"]
    cles = s["onglets"].map { |o| o["cle"] }
    assert_equal %w[overview program inscrits tasks workflow attendance feedbacks documents emails budget finances], cles
    assert_equal "/app/academy/sessions/#{@liste.id}", s["onglets"][2]["url"]
    assert_equal "/app/academy/sessions/#{@liste.id}/overview", s["onglets"][0]["url"], "Aperçu est en v2"
    assert_equal "/app/academy/sessions/#{@liste.id}/attendance", s["onglets"][5]["url"], "Présences est en v2 (A3)"
    assert_equal "/app/academy/sessions/#{@liste.id}/settings", s["reglages"], "Réglages est en v2"
    assert_nil s.dig("inscription_publique", "lien"), "inscriptions fermées : pas de lien public"
  end

  test "l'en-tête mène aux salons actifs de la session, dans la Messagerie" do
    @session.tools.where(kind: "campfire").find_each { |t| t.update!(enabled: false) }
    actif = @session.install_tool!(kind: "campfire", name: "Groupe des participant·es", creator: @moi)
    @session.install_tool!(kind: "campfire", name: "Coulisses", creator: @moi).update!(enabled: false)

    salons = lire.dig("session", "salons")
    assert_equal [ { "nom" => "Groupe des participant·es", "url" => "/app/messaging/channel/#{actif.root_recording.id}" } ], salons
  end

  test "inscriptions ouvertes : le lien public et son aperçu" do
    @session.update!(registration_mode: "open")
    i = lire["inscription_publique"]
    assert_equal "Ouverte", i["mode_libelle"]
    assert_match %r{\Ahttp://www\.example\.com/}, i["lien"]
    assert i["lien"].end_with?(i["apercu"])
  end

  test "des séances passées : plus « Ouverte », plus de lien public" do
    @session.update!(registration_mode: "open")
    seance!(Date.new(2025, 3, 3), Date.new(2025, 3, 7))
    i = lire["inscription_publique"]
    assert_equal [ "past", "Séances passées" ], i.values_at("mode", "mode_libelle")
    assert_nil i["lien"]
    assert_nil i["apercu"]
  end

  test "le dernier jour d'une séance en cours laisse les inscriptions ouvertes" do
    @session.update!(registration_mode: "open")
    seance!(Date.current - 4, Date.current)
    i = lire["inscription_publique"]
    assert_equal [ "open", "Ouverte" ], i.values_at("mode", "mode_libelle")
    assert i["lien"].present?
  end

  test "une séance encore à venir garde l'inscription ouverte, même après des séances passées" do
    @session.update!(registration_mode: "open")
    seance!(Date.new(2025, 3, 3), Date.new(2025, 3, 7))
    seance!(Date.current + 10, Date.current + 12)
    i = lire["inscription_publique"]
    assert_equal "open", i["mode"]
    assert i["lien"].present?
  end

  test "sans le grant academio : la page s'ouvre quand même (la garde est celle de l'outil Formation)" do
    InterfaceGrant.where(user: @moi, hub: @hub, interface: "academio").delete_all
    inscrire!("Alice", "confirmed")
    assert_equal 1, lire["inscriptions"].size
  end

  test "une session fermée dont je ne suis pas membre : 404, rien ne sort" do
    fermee = session!("Session fermée", membre: @autre)
    inscrire!("Secret", "confirmed", liste: fermee.training_root, tarif: tarif!(fermee.training_root, "Adulte", 10_000))
    memberships(:one_wallonie).update_column(:role, "member")
    get "/api/v1/my/academy/sessions/#{fermee.training_root.id}"
    assert_response :not_found
    assert_not_includes response.body, "Secret"
  end

  test "isolation : la liste d'un autre hub et un outil Participants hors Academy sortent en 404" do
    Membership.find_or_create_by!(user: @moi, hub: hubs(:catalunya)) { |m| m.role = "admin" }
    ailleurs = Current.set(user: @moi, hub: hubs(:catalunya)) { session!("Poda catalana", hub: hubs(:catalunya)) }
    get "/api/v1/my/academy/sessions/#{ailleurs.training_root.id}"
    assert_response :not_found

    cercle = session!("Cercle", kind: "circle")
    get "/api/v1/my/academy/sessions/#{cercle.tools.find_by(kind: "participant_list").root_recording.id}"
    assert_response :not_found
  end

  test "un jeton sans le scope projecto : 403" do
    delete session_path
    get "/api/v1/my/academy/sessions/#{@liste.id}", headers: auth_for(@moi, %w[academio])
    assert_response :forbidden
    assert_equal "insufficient_scope", JSON.parse(response.body).dig("error", "code")
    assert_equal @session.name, lire(headers: auth_for(@moi, %w[projecto])).dig("session", "nom")
  end

  # ── A2b : les gestes de la page, par les points d'API existants ──────────

  ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  # 2026-12-24 : une icône selon le mode de paiement, avant comme après l'argent reçu.
  test "la ligne dit comment l'argent est arrivé, ou le moyen choisi au formulaire tant que rien n'est reçu" do
    attendu = inscrire!("Laure", "registered", form_data: { "payment_method" => "transfer" })
    en_ligne = inscrire!("Marc", "registered", paye: 30_000, form_data: { "payment_method" => "card" })
    en_ligne.recordable.payments.sole.update!(stripe_payment_intent_id: "pi_test")
    a_la_main = inscrire!("Nora", "registered", paye: 30_000, form_data: { "payment_method" => "card" })
    especes = inscrire!("Omar", "registered", paye: 30_000)
    especes.recordable.payments.sole.update!(payment_method: "cash")
    rien = inscrire!("Paul", "registered")

    methode = lire["inscriptions"].to_h { |l| [ l["id"], l.dig("paiement", "method") ] }
    assert_equal({ "key" => "transfer", "label" => "Virement", "received_on" => nil }, methode[attendu.id])
    assert_equal({ "key" => "card", "label" => "Carte", "received_on" => Date.current.iso8601 }, methode[en_ligne.id])
    assert_equal "other", methode[a_la_main.id]["key"], "saisi à la main avant la colonne : on ne sait pas"
    assert_equal "Espèces", methode[especes.id]["label"]
    assert_nil methode[rien.id]
  end

  test "encaisser dit comment l'argent est arrivé ; un moyen inconnu, ou sur un paiement en attente, est refusé" do
    rec = inscrire!("Quentin", "registered")
    envoi = { participant_id: rec.recordable_id, amount_cents: 12_000, kind: "deposit", status: "paid" }
    post "/api/v1/payments", headers: ORIGINE, params: envoi.merge(payment_method: "cash")
    assert_response :created
    assert_equal "cash", JSON.parse(response.body).dig("payment", "payment_method")
    assert_equal "cash", rec.recordable.payments.sole.payment_method

    assert_no_difference -> { Payment.count } do
      [ { payment_method: "cheque" }, { payment_method: "gift_voucher" }, { payment_method: "cash", status: "pending" } ].each do |faux|
        post "/api/v1/payments", headers: ORIGINE, params: envoi.merge(faux)
        assert_response :unprocessable_content
        assert_equal "invalid_payment_method", JSON.parse(response.body).dig("error", "code")
      end
    end
  end

  test "le formulaire de la page : tarifs, statuts et genres de paiement, libellés v1" do
    f = lire["formulaire"]
    assert_equal [ { "id" => @base.id, "libelle" => "Participation" } ], f["tarifs"]
    assert_equal %w[registered confirmed waitlist cancelled], f["statuts"].map { |x| x["cle"] }
    assert_equal "Confirmé", f["statuts"][1]["libelle"]
    assert_equal [ "Acompte", "Solde", "Total" ], f["genres_paiement"].map { |x| x["libelle"] }
    assert_equal %w[transfer cash bancontact other], f["payment_methods"].map { |x| x["key"] }
  end

  test "inscrire quelqu'un depuis l'écran, puis changer son statut sur la ligne" do
    post "/api/v1/participant_lists/#{@liste.id}/participants", headers: ORIGINE,
         params: { first_name: "Hugo", last_name: "Exemple", email: "hugo@exemple.org", participant_category_id: @base.id, status: "registered" }
    assert_response :created
    rec_id = JSON.parse(response.body).dig("participant", "recording_id")
    ligne = lire["inscriptions"].find { |l| l["id"] == rec_id }
    assert_equal "registered", ligne["statut"]

    patch "/api/v1/participants/#{rec_id}", headers: ORIGINE, params: { status: "waitlist" }
    assert_response :success
    assert_equal [ rec_id ], lire["liste_attente"].map { |l| l["id"] }

    post "/api/v1/participant_lists/#{@liste.id}/participants", headers: ORIGINE, params: { first_name: "Hugo", last_name: "Exemple", email: "HUGO@exemple.org" }
    assert_response :unprocessable_content
    assert_equal "participant_already_registered", JSON.parse(response.body).dig("error", "code")
  end

  test "encaisser : le paiement enregistré puis marqué payé, comme « Encaisser » en v1" do
    rec = inscrire!("Ines", "registered")
    ligne = lire["inscriptions"].first
    post "/api/v1/payments", headers: ORIGINE, params: { participant_id: ligne["participant_id"], amount_cents: 10_000, kind: "deposit" }
    assert_response :created
    paiement = JSON.parse(response.body).dig("payment", "id")
    post "/api/v1/payments/#{paiement}/mark_paid", headers: ORIGINE
    assert_response :success
    apres = lire["inscriptions"].find { |l| l["id"] == rec.id }
    assert_equal [ "partial", 10_000 ], apres["paiement"].values_at("etat", "paye_cents")
  end

  test "encaisser en un geste : status paid enregistre et marque payé ensemble ; un autre statut est refusé" do
    rec = inscrire!("Iris", "registered")
    post "/api/v1/payments", headers: ORIGINE, params: { participant_id: rec.recordable_id, amount_cents: 12_000, kind: "deposit", status: "paid" }
    assert_response :created
    corps = JSON.parse(response.body)["payment"]
    assert_equal [ "paid", 12_000 ], corps.values_at("status", "amount_cents")
    assert_not_nil corps["paid_at"]
    assert_equal 12_000, lire["inscriptions"].find { |l| l["id"] == rec.id }.dig("paiement", "paye_cents")

    assert_no_difference -> { Payment.count } do
      post "/api/v1/payments", headers: ORIGINE, params: { participant_id: rec.recordable_id, amount_cents: 100, status: "refunded" }
    end
    assert_response :unprocessable_content
    assert_equal "invalid_status", JSON.parse(response.body).dig("error", "code")
  end

  test "un paiement d'inscription a un montant positif et un genre connu, par toutes les portes" do
    rec = inscrire!("Jade", "registered")
    assert_no_difference -> { Payment.count } do
      post "/api/v1/payments", headers: ORIGINE, params: { participant_id: rec.recordable_id, amount_cents: 0, status: "paid" }
      assert_response :unprocessable_content
      post "/api/v1/payments", headers: ORIGINE, params: { participant_id: rec.recordable_id, amount_cents: 500, kind: "cadeau" }
      assert_response :unprocessable_content
    end
    assert_not Payment.new(participant: rec.recordable, amount_cents: -100, kind: "full", status: "paid").valid?
  end

  test "le tarif d'une inscription est un tarif de SA session, à la création comme à la modification" do
    autre = session!("Autre session")
    tarif_ailleurs = tarif!(autre.training_root, "Tarif d'ailleurs", 5_000)
    post "/api/v1/participant_lists/#{@liste.id}/participants", headers: ORIGINE,
         params: { first_name: "Lou", last_name: "Exemple", email: "lou@exemple.org", participant_category_id: tarif_ailleurs.id }
    assert_response :unprocessable_content
    assert_nil Participant.joins(:contact).find_by(contacts: { email: "lou@exemple.org" })

    rec = inscrire!("Max", "registered")
    patch "/api/v1/participants/#{rec.id}", headers: ORIGINE, params: { participant_category_id: tarif_ailleurs.id }
    assert_response :unprocessable_content
    assert_equal @base.recordable_id, rec.recordable.reload.participant_category_id

    deuxieme = tarif!(@liste, "Réduit", 20_000)
    patch "/api/v1/participants/#{rec.id}", headers: ORIGINE, params: { participant_category_id: deuxieme.id }
    assert_response :success
    assert_equal deuxieme.recordable_id, rec.recordable.reload.participant_category_id
  end

  test "relancer l'acompte depuis la ligne : une fois par jour, et rien quand il n'y a rien à relancer" do
    rec = inscrire!("Nina", "registered")
    rec.recordable.payments.create!(amount_cents: 10_000, kind: "deposit", status: "pending")
    ligne = lire["a_traiter"].find { |l| l["id"] == rec.id } || lire["inscriptions"].find { |l| l["id"] == rec.id }
    assert_not_nil ligne.dig("paiement", "attente_jours"), "la ligne attend l'acompte : l'écran offre la relance"
    assert_not ligne.key?("encaisser_v1"), "the payment plan is edited in v2 now"

    post "/api/v1/participants/#{rec.id}/remind_deposit", headers: ORIGINE
    assert_response :success
    assert_equal "nina@exemple.org", JSON.parse(response.body)["sent_to"]
    post "/api/v1/participants/#{rec.id}/remind_deposit", headers: ORIGINE
    assert_response :conflict
    assert_equal "deposit_reminder_already_today", JSON.parse(response.body).dig("error", "code")

    payee = inscrire!("Olga", "confirmed", paye: 30_000)
    post "/api/v1/participants/#{payee.id}/remind_deposit", headers: ORIGINE
    assert_response :unprocessable_content
    assert_equal "nothing_to_remind", JSON.parse(response.body).dig("error", "code")
  end

  test "marquer une échéance payée depuis la ligne" do
    rec = inscrire!("Jules", "registered")
    plan = PaymentPlan.create!(participant: rec.recordable)
    acompte = plan.payment_installments.create!(label: "Acompte", due_on: Date.current, amount_cents: 10_000)
    plan.payment_installments.create!(label: "Solde", due_on: Date.current + 30, amount_cents: 20_000)
    assert_equal [ false, false ], lire["inscriptions"].first.dig("echeancier", "echeances").map { |e| e["payee"] }

    post "/api/v1/participants/#{rec.id}/payment_plan/installments/#{acompte.id}/mark_paid", headers: ORIGINE
    assert_response :success
    l = lire["inscriptions"].first
    assert_equal [ true, false ], l.dig("echeancier", "echeances").map { |e| e["payee"] }
    assert_equal 10_000, l.dig("paiement", "paye_cents")
  end

  test "les gestes suivent la garde v1 : une session d'un autre projet fermé reste hors d'atteinte" do
    fermee = session!("Session fermée", membre: @autre)
    secret = inscrire!("Secret", "registered", liste: fermee.training_root, tarif: tarif!(fermee.training_root, "Tarif", 10_000))
    memberships(:one_wallonie).update_column(:role, "member")
    post "/api/v1/participant_lists/#{fermee.training_root.id}/participants", headers: ORIGINE, params: { first_name: "X", last_name: "Y", email: "x@exemple.org" }
    assert_response :not_found
    patch "/api/v1/participants/#{secret.id}", headers: ORIGINE, params: { status: "cancelled" }
    assert_response :not_found
    post "/api/v1/payments", headers: ORIGINE, params: { participant_id: secret.recordable_id, amount_cents: 100 }
    assert_response :not_found
    assert_equal "registered", secret.recordable.reload.status
  end
end
