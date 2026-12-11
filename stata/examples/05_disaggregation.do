*' # 05 Disaggregation
*'
*' Break an indicator down by sex, wealth quintile, residence, education level and disability, one dimension or several at once, and see what the defaults leave out.

run _setup.do

local years "2015:2024"

*' ## Example 1: by sex
*'
*' Under-five mortality (CME_MRY0T4) for boys and girls in Albania, the United States and Brazil.

unicefdata, indicator(CME_MRY0T4) countries(ALB USA BRA) year(`years') sex(M F) clear
display _N " rows"
tabulate iso3 sex
list iso3 period sex value if _n <= 5, clean noobs
save_csv 05_ex1_by_sex

*' ## Example 2: by wealth quintile
*'
*' Stunting from household surveys (NT_ANT_HAZ_NE2) in the poorest (Q1) and richest (Q5) quintiles in India, Nigeria and Ethiopia.

unicefdata, indicator(NT_ANT_HAZ_NE2) countries(IND NGA ETH) year(`years') wealth(Q1 Q5) clear
display _N " rows"
tabulate iso3 wealth_quintile
list iso3 period wealth_quintile value if _n <= 5, clean noobs
save_csv 05_ex2_by_wealth

*' ## Example 3: by residence
*'
*' Survey stunting in urban (U) and rural (R) areas of the same countries.

unicefdata, indicator(NT_ANT_HAZ_NE2) countries(IND NGA ETH) year(`years') residence(U R) clear
display _N " rows"
tabulate iso3 residence
list iso3 period residence value if _n <= 5, clean noobs
save_csv 05_ex3_by_residence

*' ## Example 4: two dimensions at once
*'
*' Survey stunting by residence and wealth quintile together: urban and rural children in the poorest and richest quintiles.

unicefdata, indicator(NT_ANT_HAZ_NE2) countries(IND NGA ETH) year(`years') residence(U R) wealth(Q1 Q5) clear
display _N " rows"
tabulate residence wealth_quintile
list iso3 period residence wealth_quintile value if _n <= 5, clean noobs
save_csv 05_ex4_residence_wealth

*' ## Example 5: every value with ALL
*'
*' `ALL` keeps every value of a dimension: under-five mortality in Brazil for both sexes and the total.

unicefdata, indicator(CME_MRY0T4) countries(BRA) year(`years') sex(ALL) clear
display _N " rows"
tabulate sex
save_csv 05_ex5_all_sex

*' ## Example 6: what the defaults leave out
*'
*' School attendance by functional difficulty (FD_ANAR) in Bangladesh, Cuba and Argentina, with no selection. This indicator has no total for education level or disability, so the defaults keep every education level and take persons without disabilities (PD); the note names the values left out.

unicefdata, indicator(FD_ANAR) countries(BGD CUB ARG) year(`years') clear
display _N " rows"
tabulate education_level disability_status
save_csv 05_ex6_defaults

*' ## Example 7: education level and disability
*'
*' Attendance at primary level (ISCED11_1) for children without (PD) and with (PWD) functional difficulties.

unicefdata, indicator(FD_ANAR) countries(BGD CUB ARG) year(`years') education_level(ISCED11_1) disability(PD PWD) clear
display _N " rows"
list iso3 period education_level disability_status value, clean noobs
save_csv 05_ex7_disability
