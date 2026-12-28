module ProjectsHelper
  # The project's screenshot (resized), or a graph-paper placeholder with its
  # initial when it doesn't have one yet.
  def project_cover(project, variant: :card, **options)
    classes = class_names("project-cover", options.delete(:class))

    if project.screenshot.attached? && project.screenshot.blob.persisted?
      image_tag project.screenshot.variant(variant), alt: "", class: classes, loading: "lazy", decoding: "async", **options
    else
      # A span, so it can sit inside the card's <button>.
      tag.span(class: class_names(classes, "project-cover--empty"), aria: { hidden: true }) do
        tag.span(project.name.to_s.first&.upcase || "?", class: "project-cover__initial")
      end
    end
  end

  # "hackclub/auth" for display.
  def project_repo_slug(project) = project.repo&.slug || project.repo_url

  # Opens user-supplied links in a new tab without handing them our window.
  def external_link_to(name = nil, url = nil, **options, &block)
    options = { target: "_blank", rel: "noopener noreferrer nofollow ugc", **options }
    block ? link_to(name, options, &block) : link_to(name, url, options)
  end

  # "3.2 h", or minutes under an hour.
  def hackatime_duration(seconds)
    seconds < 3600 ? "#{seconds / 60} min" : "#{number_with_precision(seconds / 3600.0, precision: 1, strip_insignificant_zeros: true)} h"
  end

  # Where a decided ship is on its way to Unified, for reviewers.
  def unified_status(ship)
    return unless ship.approved?

    if ship.airtable_submitted_at then "Sent"
    elsif ship.user.ysws_ineligible? then "Not sent: its maker isn't eligible"
    elsif ship.airtable_synced_at then "On Airtable, waiting for #{ship.user.ysws_eligible? ? "their address or birthday, or a red flag" : "them to verify with Hack Club"}"
    else "Not on Airtable yet"
    end
  end

  # aria-invalid/aria-describedby for a form field, pointing at its error.
  # Goes through the form so the ids match when several forms are on a page.
  def field_aria(form, attribute)
    return {} if form.object.errors[attribute].none?

    { aria: { invalid: true, describedby: form.field_id(attribute, :error) } }
  end
end
