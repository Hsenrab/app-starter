from django import template

register = template.Library()


@register.simple_tag
def progress_data(done, needed, flags, unit, size, show_percent):
    if flags is not None and flags != "":
        flags = list(flags)
        needed = len(flags)
        done = sum(bool(flag) for flag in flags)
    else:
        done = max(0, int(done or 0))
        needed = max(0, int(needed or 0))
        flags = [index < done for index in range(min(needed, 12))]

    parts = [str(index) for index, flag in enumerate(flags, 1) if flag]
    description = f"{done} of {needed}"
    if unit:
        description += f" {unit}"
    description += " done"
    if parts and needed <= 12 and not unit:
        description += ": parts " + ", ".join(parts[:-1])
        if len(parts) > 1:
            description += " and "
        description += parts[-1]

    return {
        "done": done,
        "needed": needed,
        "flags": flags,
        "unit": unit,
        "size": size if size in ("full", "compact", "mini") else "auto",
        "show_percent": show_percent is not False,
        "smooth": bool(unit) or needed > 12,
        "percent": round(done * 100 / needed) if needed else 0,
        "value": min(done, needed),
        "max": needed or 1,
        "extra": max(done - needed, 0),
        "description": description,
    }
