
# Wave Vault Feature Analysis 

This project analyzes customer behavior and operational efficiency for Wave’s Vault savings feature, with a focus on early unlock patterns, IVR rollout impact, and staffing recommendations — designed for Wave’s product, ops, and support teams to guide feature iteration and reduce cost-to-serve.

| File / Folder                | Description                                                                                                                                           |
| ---------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------- |
| `Vault_summary.pdf`           | Main deliverable. 6-page PDF answering all 3 questions with charts, insights, and final recommendations. Includes embedded link to video walkthrough. |
| `wave_vault_analysis.sql`    | Full SQL logic, organized in modular blocks (Block 1–6). Each block includes comments and is runnable in DuckDB / MotherDuck.                         |
| `README.txt`                 | This file — summary of the contents and usage instructions.                                                                                           |

| Requirement                   | Addressed In                                       |
| ----------------------------- | -------------------------------------------------- |
| Q1: Unlock behavior patterns  | Pages 3–4 in PDF                                   |
| Q2: IVR feature impact        | Page 5                                             |
| Q3: Support staffing strategy | Pages 6–7, with model                              |
| 3–5 SQL-backed graphs         | All visualizations are from SQL outputs            |
| Assumptions clearly stated    | Page 8                                             |
| Actionable recommendations    | Embedded at end of each question section + summary |


 
 
 Technical Notes

All data transformations were done using DuckDB SQL.

No data was manipulated outside SQL other than basic plotting in Python (matplotlib/seaborn).

AHT assumption for agent modeling = 8 minutes per support unlock.

IVR launch inferred from first unlock by INTERACTIVE_VOICE_RESPONSE on 2024-12-04.

