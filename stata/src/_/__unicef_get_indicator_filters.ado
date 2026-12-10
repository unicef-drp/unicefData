*! version 0.7.0  07Dec2026
program define __unicef_get_indicator_filters, rclass
* Description: Read dataflow schema to extract dimension information
* Calculates filter-eligible dimensions (excludes REF_AREA, INDICATOR, TIME_PERIOD, UNIT_MEASURE)
* v0.7.0: Installs the schemas mid-call only when the schema folder as a whole
*         is missing, and then only the schemas (schemasonly, no replace); an
*         unknown dataflow fails at once with 601 (#329)
* v0.6.0: Installs the schemas on first need (once a session) and fails loudly
*         if still missing; finds them in PLUS/_/_dataflows (was PLUS/_dataflows)
* v0.5.0: Also exclude UNIT_MEASURE (technical field, not user disaggregation)
* v0.4.0: Fixed to only read dimensions section, not attributes section
* Author: João Pedro Azevedo (https://jpazvd.github.io)
* License: MIT

  version 11
  
  syntax, DATAflow(string) [VERbose]
  
  // Locate dataflow schema using multi-tier resolution. The 70 schemas are not
  // in the package manifest (line limit): _unicefdata_setup installs them into
  // PLUS/_/_dataflows/. Without one the key's dimension order is unknown.
  _unicef_find_schema "`dataflow'"
  local dataflow_schema "`r(fn)'"

  // The schema folder is missing as a whole (GLOBAL_DATAFLOW's schema is not
  // found): install the schemas once per session and look again, instead of
  // guessing a key. Only the schemas, and without replace, so nothing
  // installed is touched. An unknown or misspelt dataflow, with the folder
  // in place, ran a full setup with replace here, which reinstalled every
  // metadata file mid-call (#329); it now fails at once below.
  if ("`dataflow_schema'" == "" & "$UNICEFDATA_SETUP_TRIED" == "") {
    _unicef_find_schema "GLOBAL_DATAFLOW"
    if ("`r(fn)'" == "") {
      global UNICEFDATA_SETUP_TRIED 1
      display as text "Note: the dataflow schemas are not installed; installing them (_unicefdata_setup, schemasonly)..."
      capture noisily _unicefdata_setup, schemasonly quiet
      _unicef_find_schema "`dataflow'"
      local dataflow_schema "`r(fn)'"
    }
  }

  // Still missing: stop loudly. (A key guessed without the schema pinned every
  // dimension to _T, so wealth(Q1 Q5) came back as totals with no error.)
  if ("`dataflow_schema'" == "") {
    display as error "Error: no schema for dataflow `dataflow' is installed, so its dimension order is unknown."
    display as error "  Either it is not one of the package's dataflows (see: unicefdata, flows),"
    display as error "  or its schema is missing."
    display as error "  Install the schemas with:  _unicefdata_setup, replace"
    display as error `"  Offline, from a copy of the package source:  _unicefdata_setup, replace from("<path>/stata/src")"'
    error 601
  }
  
  if "`verbose'" != "" {
    display "  Dataflow: `dataflow'"
    display "  Schema: `dataflow_schema'"
  }
  
  // Extract dimensions from dataflow schema, using embedded positions if available
  local num_dimensions = 0
  local num_filter_dimensions = 0
  local all_dimensions ""
  local filter_eligible_dimensions ""
  local ref_area_pos = 0
  local indicator_pos = 0
  local time_period_pos = 0
  local in_dimensions_section = 0
  
  tempname fh
  file open `fh' using "`dataflow_schema'", read
  
  file read `fh' line
  while `"`macval(line)'"' != "" {
    // Check for section headers (dimensions: vs attributes:)
    if regexm(`"`macval(line)'"', "^dimensions:") {
      local in_dimensions_section = 1
      file read `fh' line
      continue
    }
    
    // Exit if we hit attributes: or other top-level keys (not indented)
    if regexm(`"`macval(line)'"', "^[a-z_]+:") & !regexm(`"`macval(line)'"', "^  ") {
      local in_dimensions_section = 0
    }
    
    // Only process lines when in dimensions section
    if `in_dimensions_section' == 0 {
      file read `fh' line
      continue
    }
    
    // Look for dimension lines with id and position
    // Digits too: HAZARD_*'s ISO3_PARENT was read as "ISO" (#209)
    // Format: "- id: REF_AREA" or "- id: REF_AREA" with "  position: 1"
    if regexm(`"`macval(line)'"', "- id: ([A-Z0-9_]+)") {
      local dim_id = regexs(1)
      local pos_found = 0
      local next_is_dimension = 0
      
      // Try to find position on same or next lines
      file read `fh' line
      while `"`macval(line)'"' != "" & `pos_found' == 0 & `next_is_dimension' == 0 {
        if regexm(`"`macval(line)'"', "position: ([0-9]+)") {
          local pos_num = real(regexs(1))
          local pos_found = 1
          file read `fh' line
        }
        else if regexm(`"`macval(line)'"', "^- id:") {
          // Hit next dimension; set flag to process it in next iteration
          local next_is_dimension = 1
        }
        else {
          file read `fh' line
        }
      }
      
      // If no position found, use sequential
      if `pos_found' == 0 {
        local ++num_dimensions
        local pos_num = `num_dimensions'
      }
      else {
        local num_dimensions = max(`num_dimensions', `pos_num')
      }
      
      local dimension_`pos_num' = "`dim_id'"
      local all_dimensions = "`all_dimensions' `dim_id'"
      
      // Track positions of fixed dimensions
      if "`dim_id'" == "REF_AREA" local ref_area_pos = `pos_num'
      if "`dim_id'" == "INDICATOR" local indicator_pos = `pos_num'
      if "`dim_id'" == "TIME_PERIOD" local time_period_pos = `pos_num'
      
      // Check if this dimension is filter-eligible
      // Exclude: REF_AREA (country), INDICATOR (fixed), TIME_PERIOD (year), UNIT_MEASURE (technical)
      if !inlist("`dim_id'", "REF_AREA", "INDICATOR", "TIME_PERIOD", "UNIT_MEASURE") {
        local ++num_filter_dimensions
        local filter_eligible_dimensions = "`filter_eligible_dimensions' `dim_id'"
      }
      
      if "`verbose'" != "" {
        if inlist("`dim_id'", "REF_AREA", "INDICATOR", "TIME_PERIOD", "UNIT_MEASURE") {
          display "  Dimension `pos_num': `dim_id' (fixed)"
        }
        else {
          display "  Dimension `pos_num': `dim_id' (filterable)"
        }
      }
      
      // If we hit another dimension line in the inner loop, outer loop uses it
      if `next_is_dimension' == 0 & `"`macval(line)'"' == "" {
        // Reached EOF, normal exit
      }
    }
    else {
      file read `fh' line
    }
  }
  file close `fh'
  
  // Return results including dimension positions
  return local dataflow "`dataflow'"
  return local dimensions "`all_dimensions'"
  return scalar num_dimensions = `num_dimensions'
  return scalar filter_dimensions = `num_filter_dimensions'
  return scalar ref_area_position = `ref_area_pos'
  return scalar indicator_position = `indicator_pos'
  return local filter_eligible_dimensions "`filter_eligible_dimensions'"
  
  forvalues i = 1/`num_dimensions' {
    return local dimension_`i' "`dimension_`i''"
  }
  
  // Default filter for UNICEF data (most common case)
  // Only generate defaults for filter-eligible dimensions
  local default_filter_tokens ""
  forvalues i = 1/`num_filter_dimensions' {
    local default_filter_tokens "`default_filter_tokens' _T"
  }
  return local default_filter "`default_filter_tokens'"
  return local full_filter "nofilter"
  
  if "`verbose'" != "" {
    display ""
    display "Results:"
    display "  Dataflow: `dataflow'"
    display "  Total dimensions: `num_dimensions'"
    display "  REF_AREA position: `ref_area_pos'"
    display "  INDICATOR position: `indicator_pos'"
    display "  Filter-eligible dimensions: `num_filter_dimensions'"
    display "  Filter-eligible: `filter_eligible_dimensions'"
  }

end


* Where a dataflow's schema is: setup's folder (PLUS/_/_dataflows), anywhere on
* the adopath (a source checkout), or ./_dataflows. r(fn) is empty if none.
* (The PLUS path used to be built as PLUS/_dataflows, which setup never writes.)
program define _unicef_find_schema, rclass
  version 11
  args dataflow
  local fn "`c(sysdir_plus)'_/_dataflows/`dataflow'.yaml"
  capture confirm file "`fn'"
  if _rc != 0 {
    local fn ""
    capture findfile "_dataflows/`dataflow'.yaml"
    if _rc == 0 local fn "`r(fn)'"
  }
  if "`fn'" == "" {
    capture confirm file "`c(pwd)'/_dataflows/`dataflow'.yaml"
    if _rc == 0 local fn "`c(pwd)'/_dataflows/`dataflow'.yaml"
  }
  return local fn "`fn'"
end
