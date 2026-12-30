require "test_helper"

# v2 : la liste d'un ancien outil Participants posé sur un projet qui n'est PAS une session Academy
# (`GET /api/v1/my/participant_lists/:id`) et la fiche d'une de ses inscriptions
# (`.../registrations/:registration_id`), pour l'écran React `/app/projects/:projet/participants/:liste`.
# Même garde que les écrans v1 `participant_lists#show` et `participants#edit` (membre du projet, aucun grant),
# même lecture que ceux d'une session, et jamais plus : rien d'une session Academy, d'un gabarit, d'un autre hub,
# d'un projet fermé ni d'un outil éteint.
class ApiMyParticipantListsTest < ActionDispatch::IntegrationTest
  ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @moi = users(:one)
    @autre = users(:two)
    @projet = cercle!("Cercle des inscrits")
    @outil = @projet.tools.find_by!(kind: "participant_list")
    @liste = @outil.root_recording
    @tarif = tarif!(@liste, "Plein tarif", 25_000, quota: 8)
    sign_in_as @moi
    post switch_hub_path(@hub)
  end

  def cercle!(nom, hub: @hub, membre: @moi, access: "invite_only", kind: "circle")
    projet = Project.create!(hub: hub, name: nom, kind: kind, creator: @moi, access: access)
    projet.project_memberships.create!(user: membre)
    projet.install_tool!(kind: "participant_list", name: "Participants", creator: @moi)
    projet
  end

  def tarif!(liste, libelle, prix, quota: nil)
    Recording.compose!(bucket: liste.bucket, creator: @moi, parent: liste,
                       recordable: ParticipantCategory.new(label: libelle, price_cents: prix, quota: quota), title: libelle)
  end

  def inscrire!(prenom, statut = "registered", liste: @liste, paye: 0)
    contact = liste.bucket.hub.contacts.create!(kind: "person", first_name: prenom, last_name: "Exemple", email: "#{prenom.downcase}@exemple.org")
    tarif_id = liste.id == @liste.id ? @tarif.recordable_id : nil
    rec = Recording.compose!(bucket: liste.bucket, creator: @moi, parent: liste,
                             recordable: Participant.new(contact: contact, status: statut, source: "manual", participant_category_id: tarif_id),
                             title: prenom)
    Payment.create!(participant: rec.recordable, kind: "deposit", amount_cents: paye, status: "paid", paid_at: Time.current) if paye.positive?
    rec
  end

  def lire(liste = @liste)
    get "/api/v1/my/participant_lists/#{liste.id}"
    assert_response :success
    JSON.parse(response.body).fetch("academy_session")
  end

  def fiche(rec, liste = @liste) = "/api/v1/my/participant_lists/#{liste.id}/registrations/#{rec.id}"
  def corps = JSON.parse(response.body)

  test "la liste se lit comme la v1 : l'outil, les groupes, l'argent, les fiches dans l'écran de l'outil, rien d'une session" do
    inscrire!("Alice", "confirmed", paye: 25_000)
    inscrire!("Bruno", "registered", paye: 10_000)
    inscrire!("Dora", "waitlist")
    inscrire!("Emile", "cancelled", paye: 5_000)

    s = lire
    assert_equal({ "projet" => { "id" => @projet.id, "nom" => "Cercle des inscrits" }, "titre" => @liste.title }, s["outil"])
    assert_equal @liste.id, s["id"]
    assert_equal false, s["lecture"]
    assert_equal [ "Alice", "Bruno" ], s["inscriptions"].map { |l| l["nom"].split.first }
    assert_equal [ "Dora" ], s["liste_attente"].map { |l| l["nom"].split.first }
    assert_equal [ "Emile" ], s["annulees"].map { |l| l["nom"].split.first }
    assert_equal({ "inscriptions" => 4, "confirmees" => 1, "a_confirmer" => 1, "liste_attente" => 1 },
                 s["resume"].slice("inscriptions", "confirmees", "a_confirmer", "liste_attente"))
    assert_equal 35_000, s.dig("resume", "encaisse_cents")
    assert_equal 50_000, s.dig("resume", "attendu_cents")
    assert_equal({ "prises" => 2, "capacite" => 8, "libres" => 6, "en_attente_acompte" => 0 }, s["places"].slice("prises", "capacite", "libres", "en_attente_acompte"))
    s["inscriptions"].each do |l|
      assert_equal "/app/projects/#{@projet.id}/participants/#{@liste.id}/registrations/#{l['id']}", l["fiche"]
    end
    # Ce qu'une session seule porte sort neutre.
    assert_equal [], s["onglets"]
    assert_nil s["reglages"]
    assert_nil s.dig("prix", "modifier")
    assert_equal "", s.dig("session", "parcours", "cle")
    assert_nil s.dig("session", "type")
    assert_nil s.dig("inscription_publique", "lien")
    assert_equal [], s.dig("emails_auto", "prevus")
  end

  test "lire la liste n'écrit rien : pas de jeton d'inscription publique posé" do
    @projet.update_columns(registration_mode: "open")
    assert_no_changes -> { @liste.recordable.reload.registration_token } do
      lire
    end
  end

  test "le formulaire des gestes : tarifs, statuts, genres de paiement ; rien pour qui ne fait que lire" do
    f = lire["formulaire"]
    assert_equal [ { "id" => @tarif.id, "libelle" => "Plein tarif" } ], f["tarifs"]
    assert_equal %w[registered confirmed waitlist cancelled], f["statuts"].map { |x| x["cle"] }

    ouvert = cercle!("Cercle ouvert")
    inscrire!("Lou", liste: ouvert.tools.find_by!(kind: "participant_list").root_recording)
    delete session_path
    sign_in_as @autre
    post switch_hub_path(@hub)
    s = lire(ouvert.tools.find_by!(kind: "participant_list").root_recording)
    assert_equal true, s["lecture"]
    assert_nil s["formulaire"], "un lecteur n'a aucun geste"
  end

  test "sans le grant academio ni aucun grant : la page s'ouvre (la garde est celle de l'écran v1)" do
    InterfaceGrant.where(user: @moi, hub: @hub).delete_all
    inscrire!("Alice")
    assert_equal 1, lire["inscriptions"].size
  end

  test "la fiche d'une inscription : celle de la v1, avec l'outil, la liste du projet et pas de journal d'e-mails de session" do
    rec = inscrire!("Nina", paye: 10_000)
    get fiche(rec)
    assert_response :success
    r = corps["registration"]
    assert_equal rec.id, r["id"]
    assert_equal({ "projet" => { "id" => @projet.id, "nom" => "Cercle des inscrits" }, "titre" => @liste.title }, r["outil"])
    assert_equal "/app/projects/#{@projet.id}/participants/#{@liste.id}", r.dig("session", "url")
    assert r["writable"]
    assert_equal [ "Nina", "Exemple", "nina@exemple.org" ], r["contact"].values_at("first_name", "last_name", "email")
    assert_equal [ { "id" => @tarif.id, "label" => "Plein tarif" } ], r.dig("options", "categories")
    assert_equal 1, r["payments"].size
    assert_nil r.dig("emails", "journal_url"), "le journal d'e-mails n'existe que pour une session"
    assert r.dig("emails", "can_resend")
  end

  test "une session Academy, un gabarit, un outil éteint : 404 (leur écran, ou la page v1)" do
    session = Project.create!(hub: @hub, name: "Session", kind: "academy", academy_status: "planned", registration_mode: "closed", creator: @moi)
    session.project_memberships.create!(user: @moi)
    liste_session = session.tools.find_by(kind: "participant_list")&.root_recording ||
                    session.install_tool!(kind: "participant_list", name: "Formation", creator: @moi).root_recording
    rec_session = inscrire!("Sacha", liste: liste_session)
    get "/api/v1/my/participant_lists/#{liste_session.id}"
    assert_response :not_found
    get fiche(rec_session, liste_session)
    assert_response :not_found

    gabarit = cercle!("Gabarit")
    gabarit.update_columns(is_template: true)
    get "/api/v1/my/participant_lists/#{gabarit.tools.find_by!(kind: 'participant_list').root_recording.id}"
    assert_response :not_found

    rec = inscrire!("Tom")
    @outil.update!(enabled: false)
    get "/api/v1/my/participant_lists/#{@liste.id}"
    assert_response :not_found
    get fiche(rec)
    assert_response :not_found
  end

  test "isolation : la liste ou la fiche d'un autre hub, d'une autre liste : 404 ; un projet fermé : lecture seule" do
    autre_hub = hubs(:catalunya)
    Membership.find_or_create_by!(user: @moi, hub: autre_hub) { |m| m.role = "admin" }
    ailleurs = Current.set(user: @moi, hub: autre_hub) { cercle!("Cercle catalan", hub: autre_hub) }
    liste_ailleurs = ailleurs.tools.find_by!(kind: "participant_list").root_recording
    rec_ailleurs = inscrire!("Zoé", liste: liste_ailleurs)
    get "/api/v1/my/participant_lists/#{liste_ailleurs.id}"
    assert_response :not_found
    get fiche(rec_ailleurs, liste_ailleurs)
    assert_response :not_found

    # Une inscription d'une AUTRE liste du même hub ne s'ouvre pas par celle-ci.
    voisin = cercle!("Cercle voisin")
    liste_voisin = voisin.tools.find_by!(kind: "participant_list").root_recording
    rec_voisin = inscrire!("Vic", liste: liste_voisin)
    get fiche(rec_voisin, @liste)
    assert_response :not_found

    # Un projet sur invitation dont je ne suis pas membre : tout projet actif du hub s'ouvre en lecture seule (#1170), comme en v1.
    ferme = cercle!("Cercle fermé", membre: @autre)
    liste_fermee = ferme.tools.find_by!(kind: "participant_list").root_recording
    rec_ferme = inscrire!("Secret", liste: liste_fermee)
    memberships(:one_wallonie).update_column(:role, "member")
    get "/api/v1/my/participant_lists/#{liste_fermee.id}"
    assert_response :success
    assert_equal true, corps.dig("academy_session", "lecture")
    assert_nil corps.dig("academy_session", "formulaire"), "un lecteur n'a aucun geste"

    # La fiche se lit aussi, sans geste : `writable: false`.
    get fiche(rec_ferme, liste_fermee)
    assert_response :success
    assert_equal false, corps.dig("registration", "writable"), "la fiche d'un lecteur n'a aucun geste"

    # Et rien ne s'écrit par les points d'API des gestes : refus nommé sur la fiche, 404 sur l'argent (le lecteur ne voit pas l'inscription).
    assert_no_difference -> { Payment.count } do
      patch "/api/v1/participants/#{rec_ferme.id}", headers: ORIGINE, params: { status: "confirmed" }
      assert_response :forbidden
      assert_equal "read_only_project", corps.dig("error", "code")
      post "/api/v1/payments", headers: ORIGINE, params: { participant_id: rec_ferme.recordable_id, amount_cents: 500, kind: "deposit", status: "paid" }
      assert_response :not_found
    end
    assert_equal "registered", rec_ferme.recordable.reload.status, "la fiche d'un projet que je ne fais que lire ne bouge pas"
  end

  test "un jeton sans le scope projecto : 403" do
    delete session_path
    token = ApiToken.create!(user: @moi, hub: @hub, name: "test", scopes: %w[academio])
    get "/api/v1/my/participant_lists/#{@liste.id}", headers: { "Authorization" => "Bearer #{token.raw_token}" }
    assert_response :forbidden
    assert_equal "insufficient_scope", corps.dig("error", "code")
  end

  # ── Les gestes : les mêmes points d'API que ceux d'une session, qui ne regardent pas le genre du projet ──

  test "inscrire, changer le statut, encaisser, relancer : sur la liste de l'outil" do
    post "/api/v1/participant_lists/#{@liste.id}/participants", headers: ORIGINE,
         params: { first_name: "Hugo", last_name: "Exemple", email: "hugo@exemple.org", participant_category_id: @tarif.id, status: "registered" }
    assert_response :created
    rec_id = corps.dig("participant", "recording_id")
    assert_equal [ rec_id ], lire["inscriptions"].map { |l| l["id"] }

    patch "/api/v1/participants/#{rec_id}", headers: ORIGINE, params: { status: "waitlist" }
    assert_response :success
    assert_equal [ rec_id ], lire["liste_attente"].map { |l| l["id"] }

    ligne = lire["liste_attente"].first
    post "/api/v1/payments", headers: ORIGINE, params: { participant_id: ligne["participant_id"], amount_cents: 10_000, kind: "deposit", status: "paid" }
    assert_response :created
    assert_equal 10_000, lire["liste_attente"].first.dig("paiement", "paye_cents")
  end

  test "la fiche s'enregistre et se lit : statut, tarif, covoiturage, note ; les coordonnées du contact" do
    rec = inscrire!("Ivo")
    patch "/api/v1/participants/#{rec.id}", headers: ORIGINE, as: :json,
          params: { status: "confirmed", carpooling: "offering", departure_city: "Yvoir", photo_consent: true, internal_note: "<div>À rappeler</div>" }
    assert_response :success
    patch "/api/v1/participants/#{rec.id}/contact", headers: ORIGINE, as: :json, params: { first_name: "Ivo", last_name: "Exemplaire", email: "ivo@exemple.org" }
    assert_response :success
    get fiche(rec)
    r = corps["registration"]
    assert_equal [ "confirmed", "offering", "Yvoir", true ], r["fields"].values_at("status", "carpooling", "departure_city", "photo_consent")
    assert_includes r.dig("fields", "internal_note_html"), "À rappeler"
    assert_equal "Exemplaire", r.dig("contact", "last_name")
  end

  test "en prise d'identité, la lecture reste ouverte et les gestes d'argent sont refusés (403 impersonation_refused)" do
    rec = inscrire!("Jade", paye: 10_000)
    paiement = rec.recordable.payments.first
    @moi.update!(superadmin: true)
    @hub.memberships.find_or_create_by!(user: @autre) { |m| m.role = "member" }
    @projet.project_memberships.find_or_create_by!(user: @autre)
    post "/api/v1/network/impersonations", params: { user_id: @autre.id, hub_id: @hub.id }, as: :json, headers: ORIGINE
    assert_response :created

    get fiche(rec)
    assert_response :success, "la fiche se lit"
    assert_no_difference -> { Payment.count } do
      post "/api/v1/payments", headers: ORIGINE, params: { participant_id: rec.recordable_id, amount_cents: 500, kind: "deposit", status: "paid" }
      assert_response :forbidden
      assert_equal "impersonation_refused", corps.dig("error", "code")
      post "/api/v1/participants/#{rec.id}/create_payment", headers: ORIGINE
      assert_response :forbidden
      assert_equal "impersonation_refused", corps.dig("error", "code")
    end
    post "/api/v1/participants/#{rec.id}/refund_payment", headers: ORIGINE, params: { payment_id: paiement.id, amount_cents: 10_000, manual: true }
    assert_response :forbidden
    assert_equal "impersonation_refused", corps.dig("error", "code")
    assert_equal "paid", paiement.reload.status, "rien n'est remboursé au nom de quelqu'un"
    post "/api/v1/payments/#{paiement.id}/refund", headers: ORIGINE, params: { manual: true }
    assert_response :forbidden
    assert_equal "paid", paiement.reload.status

    # Le périmètre du refus : la relance d'acompte et tout l'échéancier (poser, cocher, envoyer, retirer) en font partie.
    post "/api/v1/participants/#{rec.id}/remind_deposit", headers: ORIGINE
    assert_response :forbidden
    assert_equal "impersonation_refused", corps.dig("error", "code")
    plan = PaymentPlan.define!(rec.recordable, PaymentPlan.read_rows([ { label: "Solde", amount_euros: "100", due_on: 1.month.from_now.to_date.to_s } ]))
    echeance = plan.payment_installments.first
    post "/api/v1/participants/#{rec.recordable_id}/payment_plan/installments/#{echeance.id}/mark_paid", headers: ORIGINE
    assert_response :forbidden
    assert_equal "impersonation_refused", corps.dig("error", "code")
    assert_nil echeance.reload.marked_paid_at, "l'échéance n'est pas cochée au nom de quelqu'un"
    # Décocher une échéance cochée à la main est le même geste d'argent : refusé, et l'échéance reste cochée.
    autre_rec = inscrire!("Kim")
    autre_plan = PaymentPlan.define!(autre_rec.recordable, PaymentPlan.read_rows([ { label: "Solde", amount_euros: "100", due_on: 1.month.from_now.to_date.to_s } ]))
    echeance = autre_plan.payment_installments.first
    echeance.mark_paid!
    assert echeance.reload.unmarkable?
    post "/api/v1/participants/#{autre_rec.recordable_id}/payment_plan/installments/#{echeance.id}/unmark_paid", headers: ORIGINE
    assert_response :forbidden
    assert_equal "impersonation_refused", corps.dig("error", "code")
    assert_equal I18n.t("academio.payments.impersonation_refused"), corps.dig("error", "message")
    assert echeance.reload.marked_paid_at, "l'échéance n'est pas décochée au nom de quelqu'un"
    post "/api/v1/participants/#{rec.recordable_id}/payment_plan/deliver", headers: ORIGINE
    assert_response :forbidden
    assert_equal "impersonation_refused", corps.dig("error", "code")
    post "/api/v1/participants/#{rec.recordable_id}/payment_plan", headers: ORIGINE, as: :json,
         params: { installments: [ { amount_euros: "50", due_on: 2.months.from_now.to_date.to_s, label: "Autre" } ] }
    assert_response :forbidden
    delete "/api/v1/participants/#{rec.recordable_id}/payment_plan", headers: ORIGINE
    assert_response :forbidden
    assert_equal "impersonation_refused", corps.dig("error", "code")
    assert Participant.find(rec.recordable_id).payment_plan, "l'échéancier n'est pas retiré au nom de quelqu'un"
  end
end
