require "test_helper"

# #656 — PROBE D'EXHAUSTIVITÉ sur la règle Michael du 2026-08-05 :
# **« Il faut toujours une confirmation quand on supprime un élément. »**
#
# Pourquoi une probe plutôt qu'une passe de relecture. La règle a été posée le
# 2026-08-05 et appliquée aux surfaces To-dos/spine/coffre le jour même ; l'issue
# #656 a listé le reste du parc à la main. Un inventaire écrit à la main est vrai
# le jour où on l'écrit — au 2026-08-06, **dix-huit** des vingt-trois surfaces
# qu'il nomme étaient déjà conformes, et deux suppressions qu'il ne nommait pas
# ne l'étaient pas (retirer quelqu'un d'un projet, retirer un partage de
# palette). Ce que la règle demande, ce n'est pas de solder une liste : c'est
# qu'aucune suppression muette ne puisse plus NAÎTRE.
#
# La probe lit donc les vues, pas un inventaire. Toute soumission en DELETE doit
# porter une confirmation — ou figurer ci-dessous avec sa raison. La frontière
# est celle consignée dans `shared/_confirm_delete` : un geste d'ÉTAT réversible
# (se désabonner, retirer SON boost, se déconnecter) n'est pas une suppression et
# ne se taxe pas d'une confirmation — la taxer, c'est apprendre à cliquer « oui »
# sans lire, et le jour où la question compte, personne ne la lit plus.
class DeleteConfirmationCoverageTest < ActiveSupport::TestCase
  DELETE_CALL = /method:\s*:delete|method:\s*"delete"|turbo_method:\s*:delete|turbo_method:\s*"delete"/

  # Les gestes d'ÉTAT, chacun avec la raison qui le sort de la règle. La clé est
  # « fichier → helper de route » : elle survit à un déplacement de ligne.
  GESTES_D_ETAT = {
    "app/views/messagerie/saved.html.erb → saved_message_path" =>
      "ne plus garder de côté un message (2026-11-04) : une marque personnelle, le message reste dans son canal et se garde de nouveau d'un clic",
    "app/views/administratio/deadlines/_item.html.erb → administratio_deadline_path" =>
      "remettre une échéance à faire (2026-10-29) : retire la coche posée, l'obligation reste ; la suppression d'une échéance propre confirme",
    "app/views/administratio/deadlines/index.html.erb → administratio_deadline_path" =>
      "réactiver une obligation écartée pour la structure : elle revient dans l'échéancier, rien ne disparaît",
    "app/views/account/notifications.html.erb → notifications_silence_path" =>
      "lever SON silence : un réglage personnel, rien ne disparaît",
    "app/views/account/show.html.erb → avatar_account_path" =>
      "retirer SA photo de profil : réversible en la reposant (et la vue confirme déjà côté My Semisto)",
    "app/views/administratio/reconciliation/show.html.erb → reconcile_administratio_transaction_path" =>
      "dé-rapprocher une transaction : on défait un LIEN comptable, la transaction et la pièce restent",
    "app/views/participant_lists/emails/_messages.html.erb → participant_list_catch_up_path" =>
      "« Ignorer » un rattrapage (2026-10-24) : rien ne disparaît, on note seulement de ne plus proposer l'envoi",
    "app/views/boosts/index.html.erb → boost_notifications_path" =>
      "couper SES notifications de boost : un réglage personnel",
    "app/views/campfire_lines/_line.html.erb → remove_boost_campfire_campfire_line_path" =>
      "retirer SON boost : reposable d'un clic, c'est un avis qu'on change",
    "app/views/ping_messages/_message.html.erb → remove_boost_ping_ping_message_path" =>
      "retirer SON boost (registre chat des pings, 2026-08-17) : même geste, même raison",
    # #1061 — RÉVEILLER un chantier mis en veille. Le DELETE retire un DRAPEAU,
    # pas un projet : la phase n'a jamais bougé, le chantier reprend exactement
    # là où il s'était arrêté, et on le rendort d'un clic. La MISE en veille,
    # elle, confirme depuis la liste — c'est elle qui a un prix (le chantier
    # sort du regard de la réunion), pas le réveil.
    "app/views/conceptio/designs/index.html.erb → project_design_hold_path" =>
      "réveiller un chantier en veille : on retire un drapeau, la phase et le projet ne bougent pas — et on le rendort d'un clic",
    "app/views/concepts/show.html.erb → project_design_hold_path" =>
      "réveiller un chantier en veille depuis sa fiche : même geste, même raison",
    "app/views/hub_settings/people/index.html.erb → revoke_grant_hub_settings_person_path" =>
      "révoquer un accès d'interface : un DROIT se règle, il ne se supprime pas — et il se redonne d'un clic",
    # #1257 — le geste a DÉMÉNAGÉ avec la My Bar : elle est sortie de
    # `layouts/application` vers `shared/_my_bar`, rendu par les deux shells.
    # Même bouton, même raison, nouvelle clé.
    "app/views/shared/_my_bar.html.erb → session_path" =>
      "se déconnecter : la session se referme, rien du compte ne disparaît",
    # 2026-10-27 — le geste a quitté le cadre pour la page « Mon profil ».
    "app/views/my_semisto/profile/_entete.html.erb → my_semisto_path" =>
      "se déconnecter (depuis « Mon profil ») : la session se referme, rien du compte ne disparaît",
    "app/views/my_semisto/nursery_cart/show.html.erb → my_semisto_nursery_cart_item_path" =>
      "retirer un article du PANIER : un panier se compose et se recompose, rien n'est détruit (qualifié par #656)",
    "app/views/my_semisto/shared/_mobile_header.html.erb → my_semisto_path" =>
      "se déconnecter du portail",
    "app/views/my_semisto/shared/_sidebar.html.erb → my_semisto_path" =>
      "se déconnecter du portail",
    # ISC-1150 (#1183) — retirer une ÉTIQUETTE d'une demande du Builder. Le
    # DELETE détache un MOT, il ne supprime rien : la demande ne bouge pas,
    # l'étiquette continue d'exister dans le hub produit, et on la repose d'un
    # clic. La suppression qui a un prix, c'est celle du TAG lui-même dans
    # `/builder/tags` — et elle, elle passe par la modale à décompte serveur.
    "app/views/builder/requests/_tags.html.erb → builder_request_tag_path" =>
      "détacher une étiquette d'une demande : le mot reste, la demande reste, et on la repose d'un clic",
    # #743 — le geste a DÉMÉNAGÉ avec le bloc « Membres » : de la page projet vers
    # les lignes de « Qui participe ». Même geste, même raison, nouvelle clé.
    "app/views/projects/people/show.html.erb → mute_path" =>
      "réactiver SES notifications de quelqu'un : un réglage personnel, reposable d'un clic",
    "app/views/questions/show.html.erb → question_optout_path" =>
      "reprendre un check-in qu'on avait quitté : un réglage personnel",
    "app/views/shared/_boost_bar.html.erb → boost_path" =>
      "retirer SON boost",
    "app/views/shared/_comment_line.html.erb → boost_path" =>
      "retirer SON boost sur un commentaire (#739) : reposable d'un clic, c'est un avis qu'on change",
    "app/views/shared/_impersonation_banner.html.erb → impersonation_path" =>
      "quitter SA propre usurpation d'identité : on revient chez soi",
    "app/views/shared/_notification_item.html.erb → subscription_path" =>
      "se désabonner : on se réabonne d'un clic",
    # #1274 (ISC-1352/1353) — les deux gestes ont DÉMÉNAGÉ de fichier, pas de
    # nature : la section « Remontées » et le pied de la sidebar ont été extraits
    # en partials pour avoir une adresse que les flux Turbo puissent viser.
    "app/views/shared/_notif_footer.html.erb → notifications_silence_path" =>
      "lever SON silence",
    # ISC-887 (#1034) — les deux entrées `todolists/show → boost_path` et
    # `todos/show → boost_path` sont PARTIES avec le balisage qui les portait :
    # ces deux écrans écrivaient leurs propres pastilles de boost à côté du
    # composeur, et rendent désormais `shared/_boost_bar`. Le geste n'a pas
    # disparu, il a déménagé — et sa justification vit déjà, une seule fois,
    # à l'entrée `shared/_boost_bar.html.erb → boost_path` ci-dessus.
    "app/views/todosets/_lists.html.erb → untrack_on_hill_todolist_path" =>
      "ne plus suivre une liste sur la colline : la liste et son travail restent entiers",
    # #1035 (ISC-889) — le MÊME geste, à l'écran « Paramètres du hill chart » qui
    # le rassemble pour toutes les listes d'un coup. Même raison, autre écran.
    "app/views/hill_charts/settings.html.erb → untrack_on_hill_todolist_path" =>
      "ne plus suivre une liste sur la colline, depuis les réglages : la liste, ses tâches et l'historique du hill chart restent entiers",
    # 2026-11-04 — Food Forest Heroes : un Hero en pause REPREND sa mission.
    # Le DELETE retire une date de pause, rien d'autre : la mission, l'équipe
    # et les heures restent, et la pause se repose d'un clic.
    "app/views/my_semisto/missions/_hero_banner.html.erb → my_semisto_path" =>
      "reprendre SA mission après une pause : on retire une date, la mission et l'équipe restent entières"
  }.freeze

  # Les modales de confirmation elles-mêmes : leur bouton EST l'acte confirmé,
  # il n'a donc rien à re-confirmer. Une entrée n'est légitime ici que si le
  # fichier ne fait QUE porter la question — titre, ce qui part, oui/non.
  #
  # ISC-1057 (#1167) — la suppression d'une action de réunion a rejoint cette
  # forme : `turbo_confirm` ne sait pas nommer la tâche emportée avec la ligne
  # (« La tâche créée dans Projet · Liste sera mise à la corbeille »), et la
  # doctrine demande justement d'annoncer le prix.
  PORTEURS_DE_LA_CONFIRMATION = [
    "app/views/shared/_confirm_delete.html.erb",
    "app/views/schedule_entries/meeting_actions/deletion.html.erb",
    # ISC-1581 — la suppression (ou le retrait par son auteur) d'une PROPOSITION
    # de point, même forme : la modale nomme la proposition et dit que rien
    # n'arrive à l'ordre du jour ; son bouton est l'acte confirmé.
    "app/views/schedule_entries/agenda_proposals/deletion.html.erb"
  ].freeze

  test "aucune suppression muette : chaque DELETE confirme, ou se justifie" do
    muettes = deletes_sans_confirmation.reject { |cle, _| GESTES_D_ETAT.key?(cle) }

    assert_empty muettes.keys,
      "Suppressions sans confirmation (règle Michael 2026-08-05) :\n  " +
      muettes.map { |cle, ligne| "#{cle}  (ligne #{ligne})" }.join("\n  ") +
      "\nRemède : `data: { turbo_confirm: … }` sur le formulaire (texte qui ANNONCE le prix ou " \
      "la destination — jamais « es-tu sûr ? »), la modale `shared/_confirm_delete` quand un " \
      "DÉCOMPTE serveur donne le prix, ou une carte en place. Si c'est un geste d'ÉTAT " \
      "réversible, l'inscrire dans GESTES_D_ETAT avec sa raison."
  end

  # Le filet inverse : une justification qui ne correspond plus à rien ferait
  # croire qu'un geste est qualifié alors qu'il a changé de forme — ou disparu.
  test "aucune justification fantôme" do
    presentes = deletes_sans_confirmation.keys + deletes_avec_confirmation
    orphelines = GESTES_D_ETAT.keys - presentes

    assert_empty orphelines,
      "Ces gestes d'état ne se retrouvent plus dans les vues : #{orphelines.join(', ')}. " \
      "Retirer l'entrée, ou corriger la clé si le geste a déménagé."
  end

  test "chaque justification dit POURQUOI, pas seulement que c'est permis" do
    maigres = GESTES_D_ETAT.select { |_, raison| raison.to_s.strip.length < 15 }.keys
    assert_empty maigres, "justifications trop maigres : #{maigres.join(', ')}"
  end

  # Et la preuve à l'écran, sur les suppressions remises en conformité par #656 :
  # la confirmation est là, et son texte est RENDU (pas une clé i18n manquante).
  test "les suppressions de #656 portent un texte de confirmation résolu" do
    {
      "app/views/drafts/index.html.erb" => "ui.draft_delete_confirm",
      # #874 — l'écran des groupes a quitté Adminland pour les Paramètres du hub.
      "app/views/hub_settings/groups/index.html.erb" => "ui.group_remove_member_confirm",
      "app/views/projects/people/show.html.erb" => "ui.pp_remove_confirm",
      "app/views/my_semisto/palettes/show.html.erb" => "my_semisto.database.entry_remove_confirm"
    }.each do |vue, cle|
      src = Rails.root.join(vue).read
      # `assert` et non `assert_includes` : ce dernier recracherait la VUE ENTIÈRE
      # dans le message, et l'échec deviendrait illisible.
      assert src.include?("turbo_confirm: t(\"#{cle}\""),
        "#{vue} : la confirmation doit passer par #{cle}"
      texte = I18n.t(cle, name: "X", group: "G", default: nil)
      assert texte.present?, "#{cle} : clé i18n absente — la confirmation s'afficherait vide"
      assert_not texte.match?(/\A(Es-tu sûr|Êtes-vous sûr|Sûr)/i),
        "#{cle} : « es-tu sûr ? » est précisément ce que la doctrine interdit — annoncer le PRIX"
    end
  end

  private

  def scan_deletes
    Dir.glob(Rails.root.join("app/views/**/*.erb")).sort.each_with_object([]) do |chemin, acc|
      relatif = Pathname(chemin).relative_path_from(Rails.root).to_s
      next if PORTEURS_DE_LA_CONFIRMATION.include?(relatif)
      src = File.read(chemin)
      src.enum_for(:scan, DELETE_CALL).each do
        position = Regexp.last_match.begin(0)
        debut = src.rindex("<%", position) || 0
        fin = src.index("%>", position) || src.length
        bloc = src[debut..fin]
        helper = bloc[/([a-z_]+_path)\b/, 1] || "?"
        acc << [ "#{relatif} → #{helper}", src[0...position].count("\n") + 1, bloc.include?("turbo_confirm") ]
      end
    end
  end

  def deletes_sans_confirmation
    scan_deletes.reject { |(_, _, confirme)| confirme }.to_h { |(cle, ligne, _)| [ cle, ligne ] }
  end

  def deletes_avec_confirmation
    scan_deletes.select { |(_, _, confirme)| confirme }.map(&:first)
  end
end
