module Adminland
  # « Merge people » (#549, Basecamp Adminland) — fusionner deux comptes en
  # double, en deux temps comme la réassignation : on choisit QUI (et qui
  # survit), l'écran dit COMBIEN, puis on valide. Définitif.
  class PeopleMergesController < BaseController
    def new
      load_selection
      # v2 (2026-12) : « Fusionner des personnes » du hub est un écran de l'app (`/app/hub/settings/people-merges`),
      # qui reprend les deux comptes déjà choisis (`survivor_id`, `absorbed_id`, retrouvés DANS le hub). `?ancienne=1` et
      # la prise d'identité gardent la page v1.
      return if redirige_ecran_du_hub_vers_react(survivor_id: @survivor&.id, absorbed_id: @absorbed&.id)
      return unless @survivor && @absorbed

      if @survivor == @absorbed
        @blocked = t("ui.merge_people_same")
      else
        @blocked = blocked_reason
        @preview = @survivor.merge_preview(@absorbed) if @blocked.nil?
      end
    end

    def create
      load_selection
      if @survivor.nil? || @absorbed.nil? || @survivor == @absorbed || blocked_reason
        return redirect_back_to_form(alert: t("ui.merge_people_invalid"))
      end

      absorbed_name = @absorbed.display_name
      @survivor.merge_into!(@absorbed, actor: Current.user)
      redirect_to adminland_root_path,
                  notice: t("ui.merge_people_done", absorbed: absorbed_name, survivor: @survivor.display_name)
    rescue User::MergeError => e
      redirect_back_to_form(alert: e.message)
    end

    private

    def load_selection
      @people = current_hub.users.where(kind: "human").par_nom
      @survivor = @people.find_by(id: params[:survivor_id])
      @absorbed = @people.find_by(id: params[:absorbed_id])
    end

    def redirect_back_to_form(alert:)
      redirect_to adminland_new_people_merge_path(survivor_id: params[:survivor_id],
                                                  absorbed_id: params[:absorbed_id]), alert: alert
    end

    # Décision #549 (6) : un User est GLOBAL — la fusion touche TOUS ses hubs.
    # Un admin de hub n'engage que ce qui reste dans son périmètre : les deux
    # comptes ne doivent appartenir qu'à ce hub ; sinon, superadmin uniquement.
    # La règle vit au modèle (`User.merge_out_of_reach`, partagée avec l'API).
    def blocked_reason
      ailleurs = User.merge_out_of_reach(actor: Current.user, hub: current_hub, people: [ @survivor, @absorbed ])
      return nil if ailleurs.empty?

      t("ui.merge_people_needs_superadmin", people: ailleurs.map(&:display_name).join(", "))
    end
  end
end
