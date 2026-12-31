module ScheduleEntries
  # 2026-10-28 (Michael) — « combien de personnes sont en ligne sur le Google
  # Meet ? ». La pastille « N en ligne » à côté de « Rejoindre la visio ».
  #
  # LECTURE PURE, rendue dans un turbo-frame que `frame-refresh` relit toutes
  # les 30 s. La frontière est celle de la fiche (`visible_recording!`). Le
  # compte vient de `GoogleMeet.presents` (cache 30 s par réunion) et seulement
  # pendant le créneau (`ScheduleEntry#meet_presence_window?`) ; hors de là, ou
  # quand Google ne répond pas, le cadre est vide — jamais un « 0 » trompeur
  # ni un message d'erreur à côté d'un bouton qui, lui, marche.
  class MeetPresencesController < ApplicationController
    before_action :require_hub

    def count
      recording = visible_recording!("ScheduleEntry", params[:schedule_entry_id])
      @entry = recording.recordable
      @frame_id = frame_id
      @count = GoogleMeet.attendees(@entry.meeting_url) if @entry.meet_presence_window?
      render layout: false
    end

    private

    # Plusieurs pastilles pour la même réunion peuvent vivre sur une page (le
    # bandeau ET la ligne Lieu) : chacune a son `slot`, donc son identifiant.
    def frame_id
      slot = params[:slot].to_s[/\A[a-z_]{1,20}\z/] || "main"
      helpers.meet_presence_frame_id(@entry, slot)
    end
  end
end
