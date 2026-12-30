# frozen_string_literal: true

module Inbox
  # Where an agent's hook says what a session used: its tokens, day by day,
  # and how much of the person's weekly limit is gone. Sent beside the task,
  # by the same hook with the same token; see script/agent-hook.
  #
  # The token says whose usage it is. Nothing in the body can name another
  # person or another team, so a hook can only ever report on its owner.
  class UsagesController < BaseController
    rate_limit to: 120, within: 1.minute, by: -> { request.remote_ip }

    def create
      result = Agents::RecordUsage.call(membership: @membership, **usage_params)

      if result.success?
        head :no_content
      else
        render json: { errors: [ result.error ] }, status: :unprocessable_content
      end
    end

    private

    def usage_params
      params.permit(:agent, :external_id, :plan, :seen_at,
                    days: %i[day input_tokens cached_tokens output_tokens],
                    limits: %i[window_minutes used_percent resets_at]).to_h.deep_symbolize_keys
    end
  end
end
