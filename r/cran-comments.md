## Update - v3.0.0

This is an update of unicefData 2.3.0, on CRAN since 2026-03-03.

3.0.0 is a major version. The R, 'Python' and 'Stata' clients now give the
same result for the same call: one default (`_T`) for every dimension, one
rule for selecting disaggregations, an explanation attached to every empty
result, and errors raised the same way. Some calls therefore return
different rows or columns; NEWS.md lists each change and what to do in
existing code.

The CRAN check page for 2.3.0 shows a NOTE in the additional "donttest"
check: files written to `~/.cache/R/unicefData`. For 3.0.0 we ran
`R CMD check --as-cran --run-donttest` with
`_R_CHECK_THINGS_IN_OTHER_DIRS_=true`: the package wrote nothing outside the
check directory, and nothing in the `tools::R_user_dir()` cache. The one file
that check reported was a Microsoft Office log written to the temporary
directory by another program during the run.

## R CMD check results

0 errors | 0 warnings | 1 note

The note is the Office log described above ("checking for new files in some
other directories"); it does not come from the package.

## Test environments

* Windows 11 x64, R 4.6.1 (local): `R CMD check --as-cran --run-donttest`

## URL checks

URLs on `https://data.unicef.org/` may return HTTP 403 to automated checkers
(UNICEF uses bot detection). They are valid and open in any browser. The SDMX
API endpoint (`https://sdmx.data.unicef.org/`) responds correctly.

## Reverse dependencies

None.
