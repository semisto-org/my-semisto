require "test_helper"

# v2 : la liste d'un ancien outil Participants posé sur un projet qui n'est PAS une session Academy
# (`GET /api/v1/my/participant_lists/:id`) et la fiche d'une de ses inscriptions
# (`.../registrations/:registration_id`), pour l'écran React `/app/projects/:projet/participants/:liste`.
# Même garde que les écrans v1 `participant_lists#show` et `participants#edit` (membre du projet, aucun grant),
# même lecture que ceux d'une session, et jamais plus : rien d'une session Academy, d'un gabarit, d'un autre hub,
# d'un projet fermé ni d'un outil éteint.
class ApiMyParticipantListsTest < ActionDispatch::IntegrationTest
  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @me = users(:one)
    @other_one = users(:two)
    @projet = cercle!("Cercle des inscrits")
    @outil = @projet.tools.find_by!(kind: "participant_list")
    @selected_list = @outil.root_recording
    @rate = tarif!(@selected_list, "Plein tarif", 25_000, quota: 8)
    sign_in_as @me
    post switch_hub_path(@hub)
  end

  def cercle!(name, hub: @hub, membre: @me, access: "invite_only", kind: "circle")
    project = Project.create!(hub: hub, name: name, kind: kind, creator: @me, access: access)
    project.project_memberships.create!(user: membre)
    project.install_tool!(kind: "participant_list", name: "Participants", creator: @me)
    project
  end

  def tarif!(list, label, price, quota: nil)
    Recording.compose!(bucket: list.bucket, creator: @me, parent: list,
                       recordable: ParticipantCategory.new(label: label, price_cents: price, quota: quota), title: label)
  end

  def register!(first_name, status = "registered", liste: @selected_list, paye: 0)
    contact = liste.bucket.hub.contacts.create!(kind: "person", first_name: first_name, last_name: "Exemple", email: "#{first_name.downcase}@exemple.org")
    rate_id = liste.id == @selected_list.id ? @rate.recordable_id : nil
    rec = Recording.compose!(bucket: liste.bucket, creator: @me, parent: liste,
                             recordable: Participant.new(contact: contact, status: status, source: "manual", participant_category_id: rate_id),
                             title: first_name)
    Payment.create!(participant: rec.recordable, kind: "deposit", amount_cents: paye, status: "paid", paid_at: Time.current) if paye.positive?
    rec
  end

  def read(list = @selected_list)
    get "/api/v1/my/participant_lists/#{list.id}"
    assert_response :success
    JSON.parse(response.body).fetch("academy_session")
  end

  def fiche(rec, list = @selected_list) = "/api/v1/my/participant_lists/#{list.id}/registrations/#{rec.id}"
  def corps = JSON.parse(response.body)

  test "la liste se lit comme la v1 : l'outil, les groupes, l'argent, les fiches dans l'écran de l'outil, rien d'une session" do
    register!("Alice", "confirmed", paye: 25_000)
    register!("Bruno", "registered", paye: 10_000)
    register!("Dora", "waitlist")
    register!("Emile", "cancelled", paye: 5_000)

    s = read
    assert_equal({ "projet" => { "id" => @projet.id, "nom" => "Cercle des inscrits" }, "titre" => @selected_list.title }, s["outil"])
    assert_equal @selected_list.id, s["id"]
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
      assert_equal "/app/projects/#{@projet.id}/participants/#{@selected_list.id}/registrations/#{l['id']}", l["fiche"]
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
    assert_no_changes -> { @selected_list.recordable.reload.registration_token } do
      read
    end
  end

  test "le formulaire des gestes : tarifs, statuts, genres de paiement ; rien pour qui ne fait que lire" do
    f = read["formulaire"]
    assert_equal [ { "id" => @rate.id, "libelle" => "Plein tarif" } ], f["tarifs"]
    assert_equal %w[registered confirmed waitlist cancelled], f["statuts"].map { |x| x["cle"] }

    open = cercle!("Cercle ouvert")
    register!("Lou", liste: open.tools.find_by!(kind: "participant_list").root_recording)
    delete session_path
    sign_in_as @other_one
    post switch_hub_path(@hub)
    s = read(open.tools.find_by!(kind: "participant_list").root_recording)
    assert_equal true, s["lecture"]
    assert_nil s["formulaire"], "un lecteur n'a aucun geste"
  end

  test "sans le grant academio ni aucun grant : la page s'ouvre (la garde est celle de l'écran v1)" do
    InterfaceGrant.where(user: @me, hub: @hub).delete_all
    register!("Alice")
    assert_equal 1, read["inscriptions"].size
  end

  test "la fiche d'une inscription : celle de la v1, avec l'outil, la liste du projet et pas de journal d'e-mails de session" do
    rec = register!("Nina", paye: 10_000)
    get fiche(rec)
    assert_response :success
    r = corps["registration"]
    assert_equal rec.id, r["id"]
    assert_equal({ "projet" => { "id" => @projet.id, "nom" => "Cercle des inscrits" }, "titre" => @selected_list.title }, r["outil"])
    assert_equal "/app/projects/#{@projet.id}/participants/#{@selected_list.id}", r.dig("session", "url")
    assert r["writable"]
    assert_equal [ "Nina", "Exemple", "nina@exemple.org" ], r["contact"].values_at("first_name", "last_name", "email")
    assert_equal [ { "id" => @rate.id, "label" => "Plein tarif" } ], r.dig("options", "categories")
    assert_equal 1, r["payments"].size
    assert_nil r.dig("emails", "journal_url"), "le journal d'e-mails n'existe que pour une session"
    assert r.dig("emails", "can_resend")
  end

  test "une session Academy, un gabarit, un outil éteint : 404 (leur écran, ou la page v1)" do
    session = Project.create!(hub: @hub, name: "Session", kind: "academy", academy_status: "planned", registration_mode: "closed", creator: @me)
    session.project_memberships.create!(user: @me)
    session_list = session.tools.find_by(kind: "participant_list")&.root_recording ||
                    session.install_tool!(kind: "participant_list", name: "Formation", creator: @me).root_recording
    rec_session = register!("Sacha", liste: session_list)
    get "/api/v1/my/participant_lists/#{session_list.id}"
    assert_response :not_found
    get fiche(rec_session, session_list)
    assert_response :not_found

    template = cercle!("Gabarit")
    template.update_columns(is_template: true)
    get "/api/v1/my/participant_lists/#{template.tools.find_by!(kind: 'participant_list').root_recording.id}"
    assert_response :not_found

    rec = register!("Tom")
    @outil.update!(enabled: false)
    get "/api/v1/my/participant_lists/#{@selected_list.id}"
    assert_response :not_found
    get fiche(rec)
    assert_response :not_found
  end

  test "isolation : la liste ou la fiche d'un autre hub, d'une autre liste : 404 ; un projet fermé : lecture seule" do
    other_hub = hubs(:catalunya)
    Membership.find_or_create_by!(user: @me, hub: other_hub) { |m| m.role = "admin" }
    elsewhere = Current.set(user: @me, hub: other_hub) { cercle!("Cercle catalan", hub: other_hub) }
    list_elsewhere = elsewhere.tools.find_by!(kind: "participant_list").root_recording
    rec_elsewhere = register!("Zoé", liste: list_elsewhere)
    get "/api/v1/my/participant_lists/#{list_elsewhere.id}"
    assert_response :not_found
    get fiche(rec_elsewhere, list_elsewhere)
    assert_response :not_found

    # Une inscription d'une AUTRE liste du même hub ne s'ouvre pas par celle-ci.
    neighbour = cercle!("Cercle voisin")
    neighbour_list = neighbour.tools.find_by!(kind: "participant_list").root_recording
    rec_neighbour = register!("Vic", liste: neighbour_list)
    get fiche(rec_neighbour, @selected_list)
    assert_response :not_found

    # Un projet sur invitation dont je ne suis pas membre : tout projet actif du hub s'ouvre en lecture seule (#1170), comme en v1.
    closed = cercle!("Cercle fermé", membre: @other_one)
    closed_list = closed.tools.find_by!(kind: "participant_list").root_recording
    rec_closed = register!("Secret", liste: closed_list)
    memberships(:one_wallonie).update_column(:role, "member")
    get "/api/v1/my/participant_lists/#{closed_list.id}"
    assert_response :success
    assert_equal true, corps.dig("academy_session", "lecture")
    assert_nil corps.dig("academy_session", "formulaire"), "un lecteur n'a aucun geste"

    # La fiche se lit aussi, sans geste : `writable: false`.
    get fiche(rec_closed, closed_list)
    assert_response :success
    assert_equal false, corps.dig("registration", "writable"), "la fiche d'un lecteur n'a aucun geste"

    # Et rien ne s'écrit par les points d'API des gestes : refus nommé sur la fiche, 404 sur l'argent (le lecteur ne voit pas l'inscription).
    assert_no_difference -> { Payment.count } do
      patch "/api/v1/participants/#{rec_closed.id}", headers: ORIGIN, params: { status: "confirmed" }
      assert_response :forbidden
      assert_equal "read_only_project", corps.dig("error", "code")
      post "/api/v1/payments", headers: ORIGIN, params: { participant_id: rec_closed.recordable_id, amount_cents: 500, kind: "deposit", status: "paid" }
      assert_response :not_found
    end
    assert_equal "registered", rec_closed.recordable.reload.status, "la fiche d'un projet que je ne fais que lire ne bouge pas"
  end

  test "un jeton sans le scope projecto : 403" do
    delete session_path
    token = ApiToken.create!(user: @me, hub: @hub, name: "test", scopes: %w[academio])
    get "/api/v1/my/participant_lists/#{@selected_list.id}", headers: { "Authorization" => "Bearer #{token.raw_token}" }
    assert_response :forbidden
    assert_equal "insufficient_scope", corps.dig("error", "code")
  end

  # ── Les gestes : les mêmes points d'API que ceux d'une session, qui ne regardent pas le genre du projet ──

  test "inscrire, changer le statut, encaisser, relancer : sur la liste de l'outil" do
    post "/api/v1/participant_lists/#{@selected_list.id}/participants", headers: ORIGIN,
         params: { first_name: "Hugo", last_name: "Exemple", email: "hugo@exemple.org", participant_category_id: @rate.id, status: "registered" }
    assert_response :created
    rec_id = corps.dig("participant", "recording_id")
    assert_equal [ rec_id ], read["inscriptions"].map { |l| l["id"] }

    patch "/api/v1/participants/#{rec_id}", headers: ORIGIN, params: { status: "waitlist" }
    assert_response :success
    assert_equal [ rec_id ], read["liste_attente"].map { |l| l["id"] }

    row = read["liste_attente"].first
    post "/api/v1/payments", headers: ORIGIN, params: { participant_id: row["participant_id"], amount_cents: 10_000, kind: "deposit", status: "paid" }
    assert_response :created
    assert_equal 10_000, read["liste_attente"].first.dig("paiement", "paye_cents")
  end

  test "la fiche s'enregistre et se lit : statut, tarif, covoiturage, note ; les coordonnées du contact" do
    rec = register!("Ivo")
    patch "/api/v1/participants/#{rec.id}", headers: ORIGIN, as: :json,
          params: { status: "confirmed", carpooling: "offering", departure_city: "Yvoir", photo_consent: true, internal_note: "<div>À rappeler</div>" }
    assert_response :success
    patch "/api/v1/participants/#{rec.id}/contact", headers: ORIGIN, as: :json, params: { first_name: "Ivo", last_name: "Exemplaire", email: "ivo@exemple.org" }
    assert_response :success
    get fiche(rec)
    r = corps["registration"]
    assert_equal [ "confirmed", "offering", "Yvoir", true ], r["fields"].values_at("status", "carpooling", "departure_city", "photo_consent")
    assert_includes r.dig("fields", "internal_note_html"), "À rappeler"
    assert_equal "Exemplaire", r.dig("contact", "last_name")
  end

  test "en prise d'identité, la lecture reste ouverte et les gestes d'argent sont refusés (403 impersonation_refused)" do
    rec = register!("Jade", paye: 10_000)
    payment = rec.recordable.payments.first
    @me.update!(superadmin: true)
    @hub.memberships.find_or_create_by!(user: @other_one) { |m| m.role = "member" }
    @projet.project_memberships.find_or_create_by!(user: @other_one)
    post "/api/v1/network/impersonations", params: { user_id: @other_one.id, hub_id: @hub.id }, as: :json, headers: ORIGIN
    assert_response :created

    get fiche(rec)
    assert_response :success, "la fiche se lit"
    assert_no_difference -> { Payment.count } do
      post "/api/v1/payments", headers: ORIGIN, params: { participant_id: rec.recordable_id, amount_cents: 500, kind: "deposit", status: "paid" }
      assert_response :forbidden
      assert_equal "impersonation_refused", corps.dig("error", "code")
      post "/api/v1/participants/#{rec.id}/create_payment", headers: ORIGIN
      assert_response :forbidden
      assert_equal "impersonation_refused", corps.dig("error", "code")
    end
    post "/api/v1/participants/#{rec.id}/refund_payment", headers: ORIGIN, params: { payment_id: payment.id, amount_cents: 10_000, manual: true }
    assert_response :forbidden
    assert_equal "impersonation_refused", corps.dig("error", "code")
    assert_equal "paid", payment.reload.status, "rien n'est remboursé au nom de quelqu'un"
    post "/api/v1/payments/#{payment.id}/refund", headers: ORIGIN, params: { manual: true }
    assert_response :forbidden
    assert_equal "paid", payment.reload.status

    # Le périmètre du refus : la relance d'acompte et tout l'échéancier (poser, cocher, envoyer, retirer) en font partie.
    post "/api/v1/participants/#{rec.id}/remind_deposit", headers: ORIGIN
    assert_response :forbidden
    assert_equal "impersonation_refused", corps.dig("error", "code")
    plan = PaymentPlan.define!(rec.recordable, PaymentPlan.read_rows([ { label: "Solde", amount_euros: "100", due_on: 1.month.from_now.to_date.to_s } ]))
    due_date = plan.payment_installments.first
    post "/api/v1/participants/#{rec.recordable_id}/payment_plan/installments/#{due_date.id}/mark_paid", headers: ORIGIN
    assert_response :forbidden
    assert_equal "impersonation_refused", corps.dig("error", "code")
    assert_nil due_date.reload.marked_paid_at, "l'échéance n'est pas cochée au nom de quelqu'un"
    # Décocher une échéance cochée à la main est le même geste d'argent : refusé, et l'échéance reste cochée.
    other_rec = register!("Kim")
    other_plan = PaymentPlan.define!(other_rec.recordable, PaymentPlan.read_rows([ { label: "Solde", amount_euros: "100", due_on: 1.month.from_now.to_date.to_s } ]))
    due_date = other_plan.payment_installments.first
    due_date.mark_paid!
    assert due_date.reload.unmarkable?
    post "/api/v1/participants/#{other_rec.recordable_id}/payment_plan/installments/#{due_date.id}/unmark_paid", headers: ORIGIN
    assert_response :forbidden
    assert_equal "impersonation_refused", corps.dig("error", "code")
    assert_equal I18n.t("academio.payments.impersonation_refused"), corps.dig("error", "message")
    assert due_date.reload.marked_paid_at, "l'échéance n'est pas décochée au nom de quelqu'un"
    post "/api/v1/participants/#{rec.recordable_id}/payment_plan/deliver", headers: ORIGIN
    assert_response :forbidden
    assert_equal "impersonation_refused", corps.dig("error", "code")
    post "/api/v1/participants/#{rec.recordable_id}/payment_plan", headers: ORIGIN, as: :json,
         params: { installments: [ { amount_euros: "50", due_on: 2.months.from_now.to_date.to_s, label: "Autre" } ] }
    assert_response :forbidden
    delete "/api/v1/participants/#{rec.recordable_id}/payment_plan", headers: ORIGIN
    assert_response :forbidden
    assert_equal "impersonation_refused", corps.dig("error", "code")
    assert Participant.find(rec.recordable_id).payment_plan, "l'échéancier n'est pas retiré au nom de quelqu'un"
  end
end
