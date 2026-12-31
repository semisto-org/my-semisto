# Parité interface ↔ API — domaine « reunions ». Tiré dans `namespace :api / :v1`
# par `draw(:api_meetings)` (config/routes.rb).
#
# Les gestes de l'écran des événements/réunions qui n'avaient pas d'équivalent
# par jeton. Tous nestés sous le RECORDING de l'événement, comme le reste des
# annexes de réunion (patron CampfireLines) — jamais une ressource parallèle.
# Chaque contrôleur emprunte la MÊME méthode de modèle (ou du concern
# `ScheduleEntryComposition`) que le contrôleur web correspondant.
#
# Ce qui N'EST PAS ici est déjà couvert ailleurs : démarrer/terminer/« a eu
# lieu », lien de visio, poussée Google, annulation (`/recordings/{id}/…`),
# bascule du mode réunion (`PATCH /recordings/{id}` avec `meeting_mode`), ODJ,
# notes, propositions, relevé d'actions, heures du groupe, compte rendu Nova.

# Le composer riche d'un événement (portée récurrente comprise) —
# `ScheduleEntryComposition`, le même que l'écran et que le calendrier du hub.
post   "recordings/:recording_id/schedule_entries", to: "schedule_entries#create",
                                                    as: :reunions_schedule_entries
patch  "recordings/:id/schedule_entry", to: "schedule_entries#update", as: :reunions_schedule_entry
put    "recordings/:id/schedule_entry", to: "schedule_entries#update"
delete "recordings/:id/schedule_entry", to: "schedule_entries#destroy"

# La CORRECTION du lot d'heures de la réunion (ISC-1449) : le POST du lot est
# déjà monté (`resources :timesheets`), la correction est son PATCH.
patch "recordings/:recording_id/timesheets", to: "timesheets#update", as: :reunions_timesheets_correction
put   "recordings/:recording_id/timesheets", to: "timesheets#update"

# « Terminer ce point » — avance au suivant non traité de l'ODJ.
post "recordings/:recording_id/current_agenda_item/finish", to: "current_agenda_items#finish",
                                                           as: :reunions_current_agenda_item_finish

# La modale de détail d'une action (description, sous-tâches) et le rangement
# dans une liste NEUVE.
patch "recordings/:recording_id/meeting_actions/:id/description", to: "meeting_actions#description",
                                                                  as: :reunions_meeting_action_description
post  "recordings/:recording_id/meeting_actions/:id/subtasks", to: "meeting_actions#subtasks",
                                                               as: :reunions_meeting_action_subtasks
patch "recordings/:recording_id/meeting_actions/:id/subtasks/:subtask_id", to: "meeting_actions#toggle_subtask",
                                                                           as: :reunions_meeting_action_subtask
post  "recordings/:recording_id/meeting_actions/:id/new_todolist", to: "meeting_actions#new_todolist",
                                                                   as: :reunions_meeting_action_new_todolist

# « Tout reprendre » de « La dernière fois ».
post "recordings/:recording_id/last_time/carry_all", to: "last_times#carry_all",
                                                     as: :reunions_last_time_carry_all
# Le tri des tâches des éditions d'avant : faite, abandonnée, et leur annulation.
post   "recordings/:recording_id/last_time/settle/:meeting_action_id", to: "last_times#settle", as: :reunions_last_time_settle
delete "recordings/:recording_id/last_time/settle/:meeting_action_id", to: "last_times#unsettle"
post   "recordings/:recording_id/last_time/abandon/:meeting_action_id", to: "last_times#stopped", as: :reunions_last_time_abandon
delete "recordings/:recording_id/last_time/abandon/:meeting_action_id", to: "last_times#take_back"

# Le registre des décisions du collectif, toutes réunions confondues.
resources :decisions, only: :index

# Le compte rendu écrit À LA MAIN (la rédaction par Nova est `POST …/minutes`).
patch "recordings/:recording_id/minutes", to: "minutes#update", as: :reunions_minutes
put   "recordings/:recording_id/minutes", to: "minutes#update"

# La page riche de l'événement (un Document enfant de son recording).
post "recordings/:recording_id/page", to: "event_pages#create", as: :reunions_event_page

# « Regénérer le résumé » de Nova.
post "recordings/:recording_id/recap_summary", to: "recap_summaries#create", as: :reunions_recap_summary

# Le transcript : attribuer une voix à une personne EXTÉRIEURE créée d'un
# geste, et relancer la transcription serveur. (`retry` est un mot-clé Ruby :
# le chemin s'appelle `retry`, l'action `follow_up`, comme à l'écran.)
post "recordings/:recording_id/transcript/contact", to: "transcripts#contact", as: :reunions_transcript_contact
post "recordings/:recording_id/transcript/retry", to: "transcripts#follow_up", as: :reunions_transcript_retry
# L'écran React « Attribuer les voix » et le dépôt d'audio : ce que l'écran v1
# faisait par formulaire. Le dépôt d'audio est multipart (le fichier voyage tel
# quel, pas en JSON) ; l'écoute et le téléchargement se servent sous la même
# frontière que la page (cookie de session ou jeton).
get  "recordings/:recording_id/transcript/attribution", to: "transcripts#attribution", as: :reunions_transcript_attribution
post "recordings/:recording_id/transcript/audio", to: "transcripts#audio", as: :reunions_transcript_audio_deposit
get  "recordings/:recording_id/transcript/audio", to: "transcripts#audio_file", as: :reunions_transcript_audio
get  "recordings/:recording_id/transcript/download", to: "transcripts#download", as: :reunions_transcript_download

# 2026-11-27 (Michael) — l'INSCRIPTION PUBLIQUE à un événement : le formulaire
# (ouvrir, configurer, fermer) et les inscriptions (lire, pointer, désinscrire).
resources :event_registration_forms, only: %i[index show create update]
resources :event_registrations, only: %i[index show update]

# Le RÉSUMÉ du compte rendu (Michael, 2026-12-16) : le corriger à la main, ou
# l'écrire depuis la routine quotidienne (`source: "routine"`), et la liste des
# comptes rendus qui attendent le leur.
patch "recordings/:recording_id/recap_summary", to: "recap_summaries#update", as: :reunions_recap_summary_update
get   "recap_summaries", to: "recap_summaries#index", as: :reunions_recap_summaries
