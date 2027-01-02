# Fusion de deux comptes en double (#549, Basecamp Adminland « Merge people »).
# `survivor` garde tout ; `absorbed` disparaît. Décisions Michael 2026-08-18
# (consignées sur l'issue) : survivant désigné à l'écran, email du perdant
# conservé en alias, une seule adhésion par hub (doublon de paiement signalé,
# jamais d'avoir automatique), heures additionnées, fusion DÉFINITIVE.
#
# Le geste vit au modèle (leçon « spine invariants need model-level
# enforcement ») : `User#merge_into!` délègue ici. Chaque référence de la base
# vers `users` (et vers `members` — l'identité ASBL suit son compte) doit être
# déclarée dans un des registres ci-dessous : la probe de complétude
# (`user_merge_completeness_test`) échoue sinon. Ajouter une table qui pointe
# vers User oblige donc à dire ce que la fusion en fait.
class UserMerge
  # Références réécrites vers le survivant. `dedupe:` nomme les colonnes d'un
  # index unique incluant la colonne user : la ligne de l'absorbé qui entrerait
  # en collision avec une ligne existante du survivant est jetée (le survivant
  # gagne), les autres sont transmises.
  MOVES = {
    "agenda_items.owner_id"                 => {},
    # ISC-1060 (#1168) — QUI a marqué le point traité. Se réécrit comme le
    # porteur : la trace d'un geste d'organisateur ne s'efface pas parce que
    # deux comptes en double n'en font plus qu'un.
    "agenda_items.covered_by_id"             => {},
    # ISC-1064 (#1169) — LA DERNIÈRE PLUME sur la note partagée d'un point. Pas
    # de `dedupe:` : l'unicité de `agenda_notes` porte sur le POINT, jamais sur
    # l'utilisateur — deux comptes en double n'ont jamais deux notes sur le même
    # point. La trace se réécrit comme celle du marquage « traité » : le pied de
    # la modale continue de nommer quelqu'un qui existe.
    "agenda_notes.updated_by_id"             => {},
    # 2026-10-20 — QUI a traité une facture Billit (créée en recette, rattachée).
    "billit_invoices.processed_by_id"        => {},
    "sales_invoices.created_by_id"           => {},
    "sales_invoices.issued_by_id"            => {},
    "sales_invoices.sent_by_id"              => {},
    "coda_imports.imported_by_id"            => {},
    # 2026-10-07 — QUI a clôturé un bilan, QUI a posé une règle de contribution
    # au pot commun : des traces de geste, réécrites comme les autres.
    "contribution_closings.closed_by_id"     => {},
    "contribution_rules.created_by_id"       => {},
    # Semos (epic #826) — QUI a posé une écriture, QUI a posé une règle. L'auteur
    # d'une écriture est hors de son empreinte (`SemosEntry#compute_hash`) : la
    # réécrire ne casse pas le registre.
    "semos_entries.created_by_id"            => {},
    "semos_policies.created_by_id"           => {},
    # Audit comptable 2026-10-20 — QUI a fait un geste sur une pièce. L'id est
    # hors de l'empreinte (`FinanceAuditEvent#compute_hash`) et le nom recopié
    # (`actor_name`) reste celui du moment : réécrire l'id ne casse pas la chaîne.
    "finance_audit_events.user_id"           => {},
    "fiscal_years.closed_by_id"              => {},
    "vat_declarations.filed_by_id"           => {},
    "administrative_deadlines.done_by_id"    => {},
    "vat_adjustments.created_by_id"          => {},
    # Academy (2026-10-22) — les sondages créés suivent le survivant.
    "polls.created_by_id"                    => {},
    # 2026-10-24 — les emails écrits aux participant·es suivent le survivant.
    "training_messages.author_id"            => {},
    # 2026-10-23 — les carnets déposés suivent le survivant.
    "carnets.created_by_id"                  => {},
    # 2026-10-24 — le Playbook : signatures de pages, co-autorats de chapitre,
    # versions et « J'ai lu » suivent le survivant (un doublon tombe).
    "playbook_page_authors.user_id"          => { dedupe: %w[playbook_page_id] },
    "playbook_chapter_coauthors.user_id"     => { dedupe: %w[playbook_chapter_id] },
    "playbook_chapter_coauthors.granted_by_id" => {},
    "playbook_page_versions.author_id"       => {},
    "playbook_reads.user_id"                 => { dedupe: %w[playbook_page_id] },
    # Semos, phase 7 — QUI a posé un débouché, QUI a remis ou annulé un bon.
    "semos_outlets.created_by_id"            => {},
    "semos_redemptions.honored_by_id"        => {},
    "semos_redemptions.cancelled_by_id"      => {},
    # Semos, ISC-1610 — un signalement du contrôle suit la personne dont la
    # ligne a été retenue ; la relecture, qui l'a faite.
    "semos_flags.user_id"                    => {},
    "semos_flags.reviewed_by_id"             => {},
    # #206 — qui a agrandi l'enveloppe d'une mission suit le survivant : ses
    # propres heures restent mesurées contre l'enveloppe d'avant.
    "missions.envelope_raised_by_id"         => {},
    # ISC-1574 — l'AUTEUR d'une proposition de point. Se réécrit : la proposition
    # continue de nommer quelqu'un qui existe, et le point qu'elle deviendra aura
    # le bon porteur.
    "agenda_proposals.author_id"             => {},
    # Michael, 2026-12-15 — QUI a refusé un point (la note garde son signataire)
    # et QUI le soutient : un soutien par personne et par proposition, d'où le
    # dedupe quand les deux comptes avaient soutenu le même point.
    "agenda_proposals.refused_by_id"         => {},
    "agenda_proposal_supports.user_id"       => { dedupe: %w[agenda_proposal_id] },
    "bookmarks.user_id"                     => { dedupe: %w[bookmarkable_type bookmarkable_id] },
    "boosts.booster_id"                     => {},
    "campfire_lines.creator_id"             => {},
    # #1262 — le seuil « j'ai lu ce salon jusqu'ici ». Même contrainte que les
    # visites : l'index unique (user_id, campfire_id) interdit de réécrire la clé
    # quand les deux personnes ont ouvert le MÊME salon, `dedupe:` garde une
    # ligne. Garder le marqueur plutôt que le jeter est le bon choix pour une
    # fusion : la personne survivante ne doit pas retrouver « nouveau » tout ce
    # que l'absorbée avait déjà lu.
    "campfire_reads.user_id"                => { dedupe: %w[campfire_id] },
    "channel_mutes.user_id"                 => { dedupe: %w[channel_type channel_id] },
    "channel_favorites.user_id"             => { dedupe: %w[channel_type channel_id] },
    # #1444 — le même seuil, pour un fil de discussion.
    "thread_reads.user_id"                  => { dedupe: %w[root_type root_id] },
    "thread_unfollows.user_id"              => { dedupe: %w[root_type root_id] },
    "saved_messages.user_id"                => { dedupe: %w[message_type message_id] },
    "card_assignments.user_id"              => { dedupe: %w[card_id] },
    "card_assignments.assigner_id"          => {},
    "checkin_optouts.user_id"               => { dedupe: %w[question_recording_id] },
    "column_collapses.user_id"              => { dedupe: %w[recording_id] },
    "document_versions.author_id"           => {},
    "events.actor_id"                       => {},
    "folder_expansions.user_id"             => { dedupe: %w[recording_id] },
    "group_memberships.user_id"             => { dedupe: %w[group_id] },
    # #813 — l'export du hub garde une trace de QUI l'a demandé. Réécrit vers le
    # compte survivant : un export est un acte d'administration, il ne disparaît
    # pas parce que le compte de la personne a fusionné avec un autre.
    "hub_exports.requester_id"              => {},
    "impersonation_sessions.superadmin_id"  => {},
    "impersonation_sessions.target_user_id" => {},
    "interface_grants.user_id"              => { dedupe: %w[interface hub_id] },
    "interface_grants.granted_by_id"        => {},
    # Mail space: the box connected, the conversation in charge and the mail
    # written from the app all follow the surviving account.
    # The CRM (2026-12-24): who noted an exchange, fixed a next action, follows a contact.
    "contact_interactions.author_id"        => {},
    "contact_suggestions.decided_by_id"     => {},
    "contact_tasks.author_id"               => {},
    "contacts.referent_id"                  => {},
    "contact_requests.owner_id"             => {},
    "contact_requests.creator_id"           => {},
    "contact_request_interests.user_id"     => { dedupe: %w[contact_request_id] },
    "contact_nova_summaries.asker_id"       => {},
    "mailboxes.connected_by_id"             => {},
    "terranova_links.connected_by_id"       => {},
    "mailboxes.owner_id"                    => { dedupe: %w[hub_id] },
    "mail_conversations.assignee_id"        => {},
    "mail_conversations.binned_by_id"       => {},
    "mail_messages.author_id"               => {},
    "mail_deliveries.author_id"             => {},
    "mail_invitations.answered_by_id"       => {},
    "mail_comments.creator_id"              => {},
    "mail_reviews.author_id"                => {},
    "mail_reviews.reviewer_id"              => {},
    "mail_drafts.author_id"                 => {},
    "mail_transfers.author_id"              => {},
    "mail_tasks.author_id"                  => {},
    "mail_nova_drafts.asker_id"             => {},
    "mail_newsletters.author_id"            => {},
    "mail_newsletters.unsubscribed_by_id"   => {},
    "mail_presences.user_id"                => { dedupe: %w[mail_conversation_id] },
    "mail_signatures.user_id"               => { dedupe: %w[hub_id] },
    "mail_reads.user_id"                    => { dedupe: %w[mail_conversation_id] },
    # T4 Réunions (ISC-812) — la note de réunion par personne. Se réécrit vers
    # le survivant ; l'index unique (événement × personne) impose le
    # dédoublonnage quand les deux comptes ont pris des notes sur la même
    # réunion (le survivant garde la sienne, celle de l'absorbé est jetée).
    "meeting_notes.user_id"                 => { dedupe: %w[schedule_entry_id] },
    # T3 Réunions (ISC-819/820) — la présence sur la page d'un événement et la
    # trace « présent réel ». Se réécrit vers le survivant ; l'index unique
    # (événement × personne) impose le dédoublonnage quand les deux comptes ont
    # ouvert la même réunion.
    # Academy › Idées: who carries an idea. It follows the survivor.
    "idea_notes.owner_id"                   => {},
    # T5 Réunions (ISC-813/814) — une action de réunion porte DEUX références :
    # qui la portera (owner) et qui l'a relevée (created_by). Les deux suivent
    # le survivant — le travail relevé en séance ne s'efface pas parce que deux
    # comptes fusionnent. Aucun index unique sur ces colonnes : pas de dedupe.
    "meeting_actions.owner_id"              => {},
    "meeting_actions.created_by_id"         => {},
    "meeting_actions.abandoned_by_id"       => {},
    # Qui a consigné une décision en séance : réécrit vers le survivant, la trace reste.
    "meeting_decisions.created_by_id"       => {},
    "meeting_decisions.owner_id"            => {},
    # Les slides d'un point : qui les a jointes, qui a avancé, qui projette.
    "agenda_slide_decks.uploaded_by_id"     => {},
    "agenda_slide_decks.moved_by_id"        => {},
    "agenda_slide_decks.projector_id"       => {},
    # T8 Réunions (ISC-831) — qui a accepté ou écarté une action oubliée
    # suggérée par Nova. Suit le survivant : la décision reste attribuée, comme
    # une relecture de proposition botanique. Aucun index unique, pas de dedupe.
    "meeting_action_suggestions.resolved_by_id" => {},
    "meeting_presences.user_id"             => { dedupe: %w[schedule_entry_id] },
    # T7 Réunions (ISC-816/824/825) — le transcript et ses voix. Le déposant
    # suit le survivant (déposer un enregistrement est un acte, il ne
    # s'efface pas), et une voix attribuée à l'absorbé se réattribue au
    # survivant : c'est bien la même personne qui a parlé. Aucun index unique
    # sur ces colonnes, donc pas de dédoublonnage.
    "meeting_transcripts.created_by_id"     => {},
    "meeting_transcript_speakers.user_id"   => {},
    # L'EMPREINTE VOCALE (D16). Réécrite vers le survivant, avec dédoublonnage
    # par hub : deux comptes de la même personne peuvent avoir été enrôlés
    # séparément dans le même hub — le survivant garde la sienne, celle de
    # l'absorbé est jetée. On ne FUSIONNE pas deux empreintes : la moyenne de
    # deux moyennes dont on ignore les poids réels vaut moins que la meilleure
    # des deux, et la prochaine confirmation humaine réenrichira de toute façon.
    "voice_prints.user_id"                  => { dedupe: %w[hub_id] },
    "mentions.mentioned_user_id"            => {},
    "mentions.mentioner_id"                 => {},
    "mileage_claims.user_id"                => {},
    "mileage_claims.decided_by_id"          => {},
    "volunteer_allowances.user_id"          => {},
    "volunteer_allowances.created_by_id"    => {},
    # Semisto Experience (2026-10-07) — qui a publié la convention, invité le
    # formateur, tranché la proposition : des traces de geste, réécrites.
    "experience_agreements.published_by_id" => {},
    "experience_proposals.decided_by_id"    => {},
    "experience_trainers.invited_by_id"     => {},
    "experience_share_rules.created_by_id"  => {},
    "experience_messages.author_id"         => {},
    # ISC-1546 — qui a signalé une dépense prévue depuis la lentille Finances.
    "expenses.requested_by_id"              => {},
    "needle_updates.person_id"              => {},
    "notes.user_id"                         => { dedupe: %w[hub_id] },
    "personal_reminders.user_id"            => {}, # « Mes tâches » — rappels personnels
    "notifications.actor_id"                => {},
    "notifications.recipient_id"            => {},
    "nova_sharing_rules.shared_by_id"       => {},
    # Mémoire d'équipe — la personne qui parlait à Nova quand elle a proposé
    # un savoir : la trace suit la personne fusionnée.
    "nova_skills.proposed_by_id"            => {},
    "nova_usage_events.user_id"             => {},
    # ISC-803/804 — une proposition botanique porte deux attributions : qui l'a
    # proposée et qui l'a relue. Comme un Event ou une version de document, elles
    # se réécrivent vers le survivant : le travail de documentation ne s'efface
    # pas parce que deux comptes fusionnent. Aucun index unique ne porte sur ces
    # colonnes (il porte sur fiche × champ), donc pas de dédoublonnage.
    "plant_suggestions.proposed_by_id"      => {},
    "plant_suggestions.reviewed_by_id"      => {},
    "plant_documentations.requested_by_id"  => {},
    "plant_documentation_batches.requested_by_id" => {},
    "ping_messages.creator_id"              => {},
    "ping_participants.user_id"             => { dedupe: %w[ping_conversation_id] },
    "project_memberships.user_id"           => { dedupe: %w[project_id] },
    "project_visits.user_id"                => { dedupe: %w[project_id] },
    # #822 — jumeau de project_visits, même contrainte : l'index unique
    # (user_id, recording_id) interdit de simplement réécrire la clé quand les
    # deux personnes ont ouvert le MÊME élément. `dedupe:` garde une ligne.
    "recording_visits.user_id"              => { dedupe: %w[recording_id] },
    "projects.creator_id"                   => {},
    "public_links.creator_id"               => {},
    "push_subscriptions.user_id"            => {},
    "question_participants.user_id"         => { dedupe: %w[question_recording_id] },
    "reads.user_id"                         => { dedupe: %w[recording_id] },
    "recordings.creator_id"                 => {},
    # #1062 — QUI a mis un élément en avant. Se réécrit vers le survivant, sans
    # dédoublonnage : la colonne n'a aucune contrainte d'unicité (un recording
    # n'a qu'une mise en avant, et c'est le RECORDING qui la porte, pas une ligne
    # par personne). Réécrire plutôt que jeter : la mise en avant est un état du
    # projet — l'effacer parce que deux comptes ont fusionné ferait disparaître
    # des raccourcis que personne n'a demandé à retirer.
    "recordings.spotlighted_by_id"          => {},
    # ISC-1038 (#1161) — QUI a annulé l'événement. Réécrite vers l'absorbant,
    # sans dédoublonnage : un seul auteur par événement, aucune contrainte
    # d'unicité à violer. Jeter la référence ferait dire « Cet événement est
    # annulé » sans plus dire par qui — la première question qu'on pose.
    "retrospectives.facilitator_id"         => {}, # 2026-10-27 — qui facilite la rétro
    "schedule_entries.cancelled_by_id"      => {},
    "schedule_entries.minutes_edited_by_id" => {}, # la dernière retouche du compte rendu
    "schedule_entries.recap_summary_edited_by_id" => {}, # la correction du résumé du compte rendu
    "schedule_entry_participants.user_id"   => { dedupe: %w[schedule_entry_id] },
    # #746 — même stratégie que sa sœur : la référence se RÉÉCRIT vers l'absorbant,
    # et l'index unique (événement × personne) impose le dédoublonnage — sans lui,
    # fusionner deux organisateurs du même événement violerait la contrainte.
    "schedule_entry_organizers.user_id"     => { dedupe: %w[schedule_entry_id] },
    "subscriptions.user_id"                 => { dedupe: %w[subscribable_type subscribable_id] },
    "timesheets.user_id"                    => {},
    "todo_assignments.user_id"              => { dedupe: %w[todo_id] },
    "todo_assignments.assigner_id"          => {},
    "todo_completion_watchers.user_id"      => { dedupe: %w[todo_id] },
    "todolist_templates.creator_id"         => {},
    "todolists.responsible_id"              => {},
    "todos.completer_id"                    => {},
    "up_next_items.user_id"                 => { dedupe: %w[recording_id] },
    # #1259 — la personne qui a demandé la transcription d'un fichier. Elle est
    # l'auteur du Document produit et la seule destinataire des notifications de
    # fin : la référence suit donc le survivant, comme celle d'un transcript de
    # réunion (`meeting_transcripts.created_by_id`, l. 81).
    "upload_transcriptions.created_by_id"   => {},
    "upload_versions.author_id"             => {},
    # Alias hérités d'une fusion antérieure : ils suivent le survivant (l'email
    # de chaque alias est unique en base, aucune collision possible).
    "user_email_aliases.user_id"            => {}
  }.freeze

  # Meurent avec l'absorbé, volontairement : une session ne doit pas devenir
  # celle du survivant, un jeton API dans la nature ne doit pas changer de main.
  # ISC-1558 — une demande de lien de connexion (`login_codes`) non plus : elle
  # est partie vers l'adresse de l'absorbé, elle n'ouvrira pas le survivant.
  # Un code OAuth du MCP (`oauth_authorization_codes`) non plus : il vit dix
  # minutes, et c'est le consentement de l'absorbé qu'il porte.
  DISCARDS = %w[
    sessions.user_id
    api_tokens.user_id
    login_codes.user_id
    oauth_authorization_codes.user_id
  ].freeze

  # Réécritures qu'un UPDATE aveugle ferait mal — chacune a sa mécanique.
  SPECIALS = %w[
    memberships.user_id
    drafts.user_id
    mutes.muter_id
    mutes.muted_id
  ].freeze

  # L'identité ASBL (Member) suit son compte : les deux Members fusionnent avec
  # les deux Users. Mêmes conventions que MOVES.
  MEMBER_MOVES = {
    "nursery_orders.member_id"          => {},
    "nursery_plant_lists.contact_member_id" => {},
    "plant_comments.member_id"          => {},
    "plant_palette_entries.added_by_id" => {},
    "plant_palette_shares.member_id"    => { dedupe: %w[palette_id] },
    "plant_palette_shares.shared_by_id" => {},
    "plant_palettes.member_id"          => {},
    "plant_thumbs.member_id"            => { dedupe: %w[target_type target_id] },
    # Semos — les accords à la charte suivent le survivant ; une version qu'il
    # avait déjà acceptée lui-même garde SON accord.
    "semos_charter_acceptances.member_id" => { dedupe: %w[version] },
    # Ses bons suivent le survivant (et comptent dans SES plafonds annuels) ;
    # chacun garde le portefeuille qui l'a payé, clos avec l'absorbé.
    "semos_redemptions.member_id"         => {},
    # Ses clés d'envoi (idempotence d'un formulaire) suivent le survivant, pour
    # qu'un envoi rejoué après la fusion ne reparte pas ; une clé que le survivant
    # avait déjà, la sienne reste.
    "semos_transfer_requests.member_id"   => { dedupe: %w[key] },
    # Gouvernance (priorité 4) — ses mandats au conseil suivent le survivant.
    "board_mandates.member_id"            => {},
    # 2026-10-21 — ses adresses secondaires suivent le survivant (l'index unique
    # porte sur l'adresse seule : aucune collision possible).
    "member_emails.member_id"             => {},
    # Academy (2026-10-22) — ses réponses aux sondages et ses invitations
    # suivent le survivant ; un sondage où il avait déjà répondu garde SA ligne.
    "poll_responses.member_id"            => { dedupe: %w[poll_id] },
    "poll_invitations.member_id"          => { dedupe: %w[poll_id] },
    # 2026-10-23 — ses signatures de carnets ; un carnet qu'ils signaient tous
    # les deux garde UNE signature.
    "carnet_authors.member_id"            => { dedupe: %w[carnet_id] },
    "carnet_reads.member_id"              => {},
    # Un merci par lecteur et par carnet : celui de l'absorbé tombe s'il fait doublon.
    "carnet_thanks.member_id"             => { dedupe: %w[carnet_id] },
    # Phase 2 : ses propositions et ses demandes suivent le survivant ; une
    # demande pour laquelle ils avaient voté tous les deux garde UN vote.
    "carnets.proposed_by_id"              => {},
    "carnet_requests.member_id"           => {},
    "carnet_request_votes.member_id"      => { dedupe: %w[carnet_request_id] },
    # Ses rôles éditoriaux (relecteur, graphiste) ; un rôle qu'ils tenaient
    # tous les deux dans le même hub reste UN rôle.
    "carnet_team_members.member_id"       => { dedupe: %w[hub_id role] },
    # 2026-10-28 — ses annonces de la marketplace suivent le survivant.
    "marketplace_listings.member_id"      => {},
    "marketplace_listings.validated_by_id" => {},
    "marketplace_listings.withdrawn_by_id" => {},
    "marketplace_moderators.member_id"    => { dedupe: %w[hub_id] },
    "marketplace_rewards.member_id"       => {},
    "marketplace_orders.buyer_id"         => {},
    "marketplace_orders.seller_id"        => {},
    "marketplace_orders.cancelled_by_id"  => {},
    # 2026-11-03 — ses missions de Food Forest Hero suivent le survivant.
    "mission_interests.member_id"         => { dedupe: %w[mission_id] },
    "missions.referent_id"                => {},
    "missions.created_by_id"              => {},
    "mission_assignments.member_id"       => {},
    "mission_assignments.assigned_by_id"  => {},
    "member_badges.member_id"             => { dedupe: %w[key] },
    "member_badges.awarded_by_id"         => {},
    "members.welcome_met_by_id"           => {},
    "mission_updates.author_id"           => {},
    "mission_assignments.ended_by_id"     => {},
    "mission_votes.member_id"             => { dedupe: %w[mission_id] },
    "mission_thanks.from_member_id"       => {},
    "mission_thanks.to_member_id"         => {},
    "hero_month_votes.voter_id"           => { dedupe: %w[hub_id month] },
    "hero_month_votes.candidate_id"       => {},
    "mission_assignments.mentor_id"       => {}
  }.freeze

  # `users.member_id` : réglé par construction — le User absorbé est détruit
  # AVANT son Member (has_one :user, restrict_with_error). Les trois autres ont
  # leur mécanique (unicité par hub, collapse d'adhésion, panier unique). Le
  # portefeuille Semos aussi : un registre immuable ne se réécrit pas (D12).
  # Les demandes de code d'un membre sans compte (`login_codes.member_id`,
  # 2026-12-16) meurent avec le Member absorbé (`dependent: :delete_all`),
  # pour la même raison que `login_codes.user_id` dans DISCARDS.
  MEMBER_SPECIALS = %w[
    login_codes.member_id
    users.member_id
    contacts.member_id
    member_enrollments.member_id
    nursery_carts.member_id
    semos_accounts.member_id
  ].freeze

  attr_reader :survivor, :absorbed, :actor

  # `keep_email_for_login:` (2026-10-21) — l'email de l'absorbé devient une
  # adresse SECONDAIRE confirmée du survivant (elle ouvre la porte) au lieu d'une
  # simple trace de fusion (#549, qui ne l'ouvre pas). C'est le cas des doublons
  # « Gmail perso + @semisto.org » : la même personne, deux adresses à elle.
  def initialize(survivor:, absorbed:, actor:, keep_email_for_login: false)
    @survivor = survivor
    @absorbed = absorbed
    @actor = actor
    @keep_email_for_login = keep_email_for_login
  end

  # Le récapitulatif AVANT d'agir (#549) : ce que la fusion déplacerait. Une
  # action définitive ne part jamais sans que l'écran ait dit combien.
  def preview
    {
      recordings: Recording.where(creator_id: absorbed.id).count,
      events: Event.where(actor_id: absorbed.id).count,
      comments: Recording.where(creator_id: absorbed.id, recordable_type: "Comment").count,
      boosts: Boost.where(booster_id: absorbed.id).count,
      subscriptions: Subscription.where(user_id: absorbed.id).count,
      assignments: TodoAssignment.where(user_id: absorbed.id).count + CardAssignment.where(user_id: absorbed.id).count,
      timesheet_hours: Timesheet.where(user_id: absorbed.id).sum(:hours).to_f,
      enrollments: absorbed.member_id ? MemberEnrollment.where(member_id: absorbed.member_id).count : 0,
      double_paid_hubs: double_paid_hub_names
    }
  end

  def perform!
    validate_mergeable!

    snapshot = { "id" => absorbed.id, "name" => absorbed.full_name, "email" => absorbed.email_address } # #1063 — pièce d'audit : nom complet
    counts = preview
    absorbed_member = absorbed.member
    absorbed_email = absorbed.email_address
    # Typed in and never proved, it waits for its confirmation (`User#proven_emails`).
    absorbed_proven = !absorbed.email_unproven?

    User.transaction do
      MOVES.each { |fk, spec| move!(fk, spec) }
      merge_memberships!
      merge_drafts!
      merge_mutes!
      merge_members!(absorbed_member) if absorbed_member && absorbed_member.id != survivor.member_id

      # L'ordre est contraint : le User d'abord (sinon Member#user restrict), puis
      # l'alias (sa validation refuse l'email d'un compte VIVANT), puis le Member.
      absorbed.reload.destroy!
      if @keep_email_for_login && survivor.member
        # La secondaire refuse une adresse encore portée par un Member : celui de
        # l'absorbé part d'abord.
        absorbed_member.reload.destroy! if absorbed_member && absorbed_member.id != survivor.member_id
        survivor.member.secondary_emails.create!(email: absorbed_email, confirmed_at: (Time.current if absorbed_proven))
      else
        survivor.email_aliases.create!(email_address: absorbed_email)
        absorbed_member.reload.destroy! if absorbed_member && absorbed_member.id != survivor.member_id
      end

      Event.create!(
        bucket: nil, target: survivor, actor: actor, action: "user_merged",
        details: {
          "merged_user" => snapshot,
          "counts" => counts.except(:double_paid_hubs, :timesheet_hours),
          "timesheet_hours" => counts[:timesheet_hours],
          "double_paid_hubs" => counts[:double_paid_hubs]
        }
      )
    end

    survivor
  end

  private

  def validate_mergeable!
    raise User::MergeError, "on ne peut pas fusionner un compte avec lui-même" if absorbed.nil? || absorbed.id == survivor.id
    raise User::MergeError, "les deux comptes doivent exister" unless survivor.persisted? && absorbed.persisted?
    raise User::MergeError, "on ne fusionne pas un compte IA" if survivor.ai? || absorbed.ai?
    raise User::MergeError, "la fusion exige un acteur" if actor.nil?
    raise User::MergeError, "on ne fusionne pas son propre compte courant" if actor.id == absorbed.id
  end

  # Réécrit table.colonne de l'absorbé vers le survivant, en jetant d'abord les
  # lignes qui violeraient un index unique (IS NOT DISTINCT FROM : les colonnes
  # nullables comme interface_grants.hub_id comparent NULL = NULL).
  def move!(fk, spec, from: absorbed.id, to: survivor.id)
    table, column = fk.split(".")
    if (keys = spec[:dedupe])
      cond = keys.map { |k| "t2.#{k} IS NOT DISTINCT FROM t.#{k}" }.join(" AND ")
      execute(<<~SQL)
        DELETE FROM #{table} t
        WHERE t.#{column} = #{Integer(from)}
          AND EXISTS (SELECT 1 FROM #{table} t2 WHERE t2.#{column} = #{Integer(to)} AND #{cond})
      SQL
    end
    execute("UPDATE #{table} SET #{column} = #{Integer(to)} WHERE #{column} = #{Integer(from)}")
  end

  def execute(sql) = ActiveRecord::Base.connection.execute(sql)

  # Une seule Membership par hub. La fusion ne dégrade jamais les droits : si
  # l'absorbé était admin d'un hub où le survivant est simple membre, le
  # survivant devient admin — AVANT la destruction du doublon, pour que le
  # garde-fou « dernier admin » trouve toujours un admin en place.
  def merge_memberships!
    Membership.where(user_id: absorbed.id).find_each do |ms|
      existing = Membership.find_by(user_id: survivor.id, hub_id: ms.hub_id)
      if existing
        existing.update!(role: "admin") if ms.admin? && !existing.admin?
        ms.destroy!
      else
        ms.update!(user_id: survivor.id)
      end
    end
  end

  # Les brouillons changent de main, et l'id de l'absorbé disparaît des listes
  # « En publiant, prévenir… » de TOUS les brouillons (pas seulement les siens).
  def merge_drafts!
    Draft.where(user_id: absorbed.id).update_all(user_id: survivor.id)
    Draft.where("notify_user_ids @> ?", [ absorbed.id ].to_json).find_each do |draft|
      ids = (draft.notify_user_ids.map(&:to_i) - [ absorbed.id ] + [ survivor.id ]).uniq
      draft.update_column(:notify_user_ids, ids)
    end
  end

  # Les silences suivent (dans les deux sens), puis on efface la paire réflexive
  # que laisserait un silence mutuel entre les deux comptes fusionnés.
  def merge_mutes!
    move!("mutes.muter_id", { dedupe: %w[muted_id] })
    move!("mutes.muted_id", { dedupe: %w[muter_id] })
    Mute.where(muter_id: survivor.id, muted_id: survivor.id).delete_all
  end

  # Public pour `MemberMerge` (2026-10-21), qui fusionne deux MEMBRES dont
  # l'absorbé n'a pas de compte : même registre, même mécanique.
  public

  def merge_members!(absorbed_member, surviving_member = survivor.member)
    raise User::MergeError, "le compte survivant n'a pas d'identité membre" if surviving_member.nil?

    MEMBER_MOVES.each { |fk, spec| move!(fk, spec, from: absorbed_member.id, to: surviving_member.id) }
    merge_contact_links!(surviving_member, absorbed_member)
    merge_enrollments!(surviving_member, absorbed_member)
    merge_nursery_cart!(surviving_member, absorbed_member)
    merge_semos_wallets!(surviving_member, absorbed_member)
  end

  private

  # Semos (D12/P57 du plan, epic #826) — fusionner deux portefeuilles sans
  # réécrire une seule écriture. Si seul l'absorbé en a un, il passe au survivant
  # tel quel (les écritures visent le compte, pas la personne). Si les deux en
  # ont un, le solde de l'absorbé rejoint celui du survivant par une écriture de
  # clôture, visible dans les deux historiques, puis le portefeuille de l'absorbé
  # est clos — rattaché au survivant, avec son historique, sans compter comme un
  # second portefeuille ouvert.
  def merge_semos_wallets!(surviving_member, absorbed_member)
    absorbed_accounts = SemosAccount.where(member_id: absorbed_member.id)
    return unless absorbed_accounts.exists?

    keep = SemosAccount.wallet_of(surviving_member)
    absorbed_accounts.find_each do |account|
      if keep.nil? && !account.closed?
        account.update!(member: surviving_member)
        keep = account
        next
      end

      unless account.closed?
        balance = account.balance_cents
        memo = I18n.t("semos.merge.closing_memo", name: absorbed_member.name)
        if balance.positive?
          Semos::Ledger.post!(debit: account, credit: keep, amount_cents: balance, kind: "closing", memo: memo, actor: actor)
        elsif balance.negative?
          Semos::Ledger.post!(debit: keep, credit: account, amount_cents: -balance, kind: "closing", memo: memo, actor: actor)
        end
      end
      account.update!(member: surviving_member, status: "closed", closed_at: account.closed_at || Time.current)
    end
  end

  # Contact est unique par (hub, member) : en cas de conflit le lien CRM du
  # survivant gagne et la fiche de l'absorbé est déliée — signe que ces deux
  # CONTACTS sont eux-mêmes des doublons, à fusionner par le geste Contacto.
  def merge_contact_links!(surviving_member, absorbed_member)
    taken = Contact.where(member_id: surviving_member.id).pluck(:hub_id)
    Contact.where(member_id: absorbed_member.id, hub_id: taken).update_all(member_id: nil)
    Contact.where(member_id: absorbed_member.id).update_all(member_id: surviving_member.id)
  end

  # Décision #549 (3) : une seule adhésion par hub. L'adhésion du survivant est
  # gardée et TOUT l'historique de l'autre (cotisations, changements de type,
  # demandes effectif) vient s'y ranger — un double paiement reste donc visible,
  # l'avoir est un geste manuel. Une adhésion active ne redevient jamais inactive.
  def merge_enrollments!(surviving_member, absorbed_member)
    MemberEnrollment.where(member_id: absorbed_member.id).find_each do |enrollment|
      keep = MemberEnrollment.find_by(member_id: surviving_member.id, hub_id: enrollment.hub_id)
      if keep
        MembershipFee.where(member_enrollment_id: enrollment.id).update_all(member_enrollment_id: keep.id)
        MembershipTypeChange.where(member_enrollment_id: enrollment.id).update_all(member_enrollment_id: keep.id)
        FullMemberRequest.where(member_enrollment_id: enrollment.id).update_all(member_enrollment_id: keep.id)
        keep.update!(status: "active") if enrollment.status == "active" && keep.status != "active"
        enrollment.destroy!
      else
        enrollment.update!(member_id: surviving_member.id)
      end
    end
  end

  # Un panier pépinière par membre : celui du survivant gagne, celui de
  # l'absorbé part avec son Member (dependent: :destroy).
  def merge_nursery_cart!(surviving_member, absorbed_member)
    return if Nursery::Cart.exists?(member_id: surviving_member.id)
    Nursery::Cart.where(member_id: absorbed_member.id).update_all(member_id: surviving_member.id)
  end

  # Les hubs où LES DEUX comptes ont une cotisation payée — le signal « payé
  # deux fois » du récapitulatif (décision #549 : signalé, jamais d'avoir auto).
  def double_paid_hub_names
    return [] unless survivor.member_id && absorbed.member_id
    paid_hub_ids = ->(member_id) {
      MembershipFee.joins(:member_enrollment)
                   .where(status: "paid", member_enrollments: { member_id: member_id })
                   .distinct.pluck(:hub_id)
    }
    Hub.where(id: paid_hub_ids.call(survivor.member_id) & paid_hub_ids.call(absorbed.member_id)).order(:name).pluck(:name)
  end
end
