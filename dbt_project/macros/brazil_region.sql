{% macro brazil_region(state_col) -%}
    CASE
        WHEN UPPER(TRIM({{ state_col }})) IN ('SP', 'RJ', 'MG', 'ES') THEN 'Southeast'
        WHEN UPPER(TRIM({{ state_col }})) IN ('PR', 'SC', 'RS') THEN 'South'
        WHEN UPPER(TRIM({{ state_col }})) IN ('BA', 'PE', 'CE', 'MA', 'PB', 'RN', 'AL', 'PI', 'SE') THEN 'Northeast'
        WHEN UPPER(TRIM({{ state_col }})) IN ('DF', 'GO', 'MT', 'MS') THEN 'Central-West'
        WHEN UPPER(TRIM({{ state_col }})) IN ('PA', 'AM', 'RO', 'TO', 'AC', 'AP', 'RR') THEN 'North'
        ELSE 'Other'
    END::VARCHAR(30)
{%- endmacro %}
