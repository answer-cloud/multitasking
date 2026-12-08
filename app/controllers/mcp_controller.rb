# frozen_string_literal: true

# How Claude, ChatGPT, Codex and Antigravity ask what you got done: a Model
# Context Protocol server with one read-only tool.
#
# One address speaking JSON-RPC, answered in plain JSON. No streams and no
# server-side session — every call is one question and one answer, which is
# all the protocol asks of a server that only has tools. That is four methods,
# so it is written out here rather than taken from a gem.
#
# There is no browser session either. The caller proves who it is with an
# access token from Oauth::TokensController, sent as a bearer token. A caller
# without one is told where to send the person to sign in, which is how these
# apps find the consent page by themselves from nothing but this address.
class McpController < ActionController::API
  include ActionController::HttpAuthentication::Token::ControllerMethods

  # Newest first. A client that asks for one of these gets it; any other gets
  # the newest, and decides for itself whether it can carry on.
  VERSIONS = %w[2025-11-25 2025-06-18 2025-03-26].freeze

  TOOL = {
    name: "what_i_did",
    title: "What I did",
    description: "Lists the tasks the signed-in person finished (ticked off) in Done on one day, or over a run of days: " \
                 "grouped by team and day, each with its time, project, link and notes. Use it whenever they ask what " \
                 "they did, finished, shipped or worked on — for a standup, a timesheet, a weekly summary. Days are " \
                 "read in each team's own time zone, so prefer \"today\" and \"yesterday\" to working the date out.",
    inputSchema: {
      type: "object",
      properties: {
        date: { type: "string", description: "The day: YYYY-MM-DD, \"today\" or \"yesterday\". Today when left out." },
        end_date: { type: "string", description: "The last day of a run of days, in the same forms. At most #{WorkLog::MAX_DAYS} days." }
      },
      additionalProperties: false
    },
    annotations: { readOnlyHint: true, openWorldHint: false }
  }.freeze

  METHOD_NOT_FOUND = { error: { code: -32_601, message: "Method not found." } }.freeze
  UNKNOWN_TOOL = { error: { code: -32_602, message: "Unknown tool." } }.freeze

  rate_limit to: 120, within: 1.minute, by: -> { request.remote_ip }

  before_action :set_grant

  # A GET would open a stream for the server to speak first. It never does.
  def show = head :method_not_allowed

  def create
    message = JSON.parse(request.raw_post)
    return render_invalid(-32_600, "Invalid request.") unless message.is_a?(Hash)
    # A notification, or an answer to something we never asked: nothing to say.
    return head :accepted unless message.key?("id") && message["method"].is_a?(String)

    render json: { jsonrpc: "2.0", id: message["id"], **answer(message["method"], message["params"]) }
  rescue JSON::ParserError
    render_invalid(-32_700, "Parse error.")
  end

  private

  # The one lookup here that does not start from a team: the token says who
  # this is, and WorkLog goes through their teams from there.
  def set_grant
    @grant = authenticate_with_http_token { |token, _| OauthGrant.with_access_token(token) }
    return if @grant

    response.headers["WWW-Authenticate"] = %(Bearer resource_metadata="#{oauth_protected_resource_url}")
    head :unauthorized
  end

  def answer(name, arguments)
    arguments = {} unless arguments.is_a?(Hash)

    case name
    when "initialize" then { result: handshake(arguments["protocolVersion"]) }
    when "ping" then { result: {} }
    when "tools/list" then { result: { tools: [ TOOL ] } }
    when "tools/call" then call_tool(arguments)
    else METHOD_NOT_FOUND
    end
  end

  def handshake(version)
    {
      protocolVersion: VERSIONS.include?(version) ? version : VERSIONS.first,
      capabilities: { tools: {} },
      serverInfo: { name: "done", title: Rails.configuration.x.app_name, version: "1.0.0" },
      instructions: "Answers what the signed-in person got done on a given day, from the tasks they ticked off."
    }
  end

  # A date we could not read is the tool's own answer, flagged as a failure —
  # the assistant can read it and try again — not a protocol error.
  def call_tool(call)
    return UNKNOWN_TOOL unless call["name"] == TOOL[:name]

    arguments = call["arguments"].is_a?(Hash) ? call["arguments"] : {}
    { result: said(WorkLog.new(user: @grant.user, from: arguments["date"], to: arguments["end_date"]).to_s) }
  rescue WorkLog::Invalid => error
    { result: said(error.message, failed: true) }
  end

  def said(text, failed: false) = { content: [ { type: "text", text: text } ], isError: failed }

  def render_invalid(code, message)
    render json: { jsonrpc: "2.0", id: nil, error: { code: code, message: message } }, status: :bad_request
  end
end
