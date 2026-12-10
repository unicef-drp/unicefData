*! version 1.0.0  08dec2026
*! _unicef_utc_now: the current time as an ISO 8601 stamp, in UTC when it can be
*! Author: Joao Pedro Azevedo (UNICEF)
*!
*! Returns:
*!   r(stamp)  YYYY-MM-DDTHH:MM:SSZ (UTC), or YYYY-MM-DDTHH:MM:SS (local time,
*!             no offset) when UTC is not available
*!   r(utc)    1 if r(stamp) is UTC, 0 if it is local time
*!
*! Option nopython (for tests): skip Python and return local time.
*!
*! Stata has no UTC clock. UTC comes from Python, when Stata's Python
*! integration is set up (set python_exec), as unicefdata's retrieved_at does.
*! Otherwise the stamp is local time without the Z: never local time with a Z,
*! which says UTC and was off by the UTC offset (#228: a sync at 16:33 UTC on a
*! CET machine wrote 17:33:04Z). Python and R write real UTC.

program define _unicef_utc_now, rclass
    version 14
    syntax [, NOPYthon]
    local stamp ""
    if (`"`c(python_exec)'"' != "" & "`nopython'" == "") {
        capture python: from datetime import datetime, timezone; from sfi import Macro; Macro.setLocal("stamp", datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"))
        if (_rc) local stamp ""
    }
    local utc = ("`stamp'" != "")
    if (!`utc') {
        local stamp : di %tcCCYY-NN-DD!THH:MM:SS clock("`c(current_date)' `c(current_time)'", "DMYhms")
        local stamp = strtrim("`stamp'")
    }
    return local stamp "`stamp'"
    return scalar utc = `utc'
end
