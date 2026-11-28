# Graph Mining on the email-Eu-core network

Data Mining Labs project — mining a real network with **Neo4j, Cypher and the Graph Data Science (GDS) library**.

**Team:** Fahd Chaib · Abdallah Alnajjar · Mohamed Taha El Azizi

**Lecturer and lab instructor:** Prof. Berkani Safaa

## The question

> Does the e-mail traffic of a large research institution follow its official structure (42 departments), and who are the people who connect the departments?

## The data

[email-Eu-core](https://snap.stanford.edu/data/email-Eu-core.html) from Stanford SNAP: e-mails exchanged between members of a European research institution (Oct 2003 – May 2005), plus the department of each person.

| | Value |
|---|---|
| People (nodes) | 1,005 loaded, 986 analysed |
| E-mail links (directed edges) | 25,571 loaded, 24,929 after removing 642 self-loops |
| Departments (ground truth) | 42 |

## Key results

| Question | Result |
|---|---|
| Degree | mean 25.3, max 345; 7 of the top-10 hubs are in department D36 |
| Distances | 1 connected component, average path 2.59, diameter 7 — a small world |
| Triangles | 105,461, that is 18.3 × a random graph; clustering 0.407 vs 0.033 |
| Betweenness | D36 hubs plus four brokers (5, 64, 377, 129) connect the communities |
| Louvain | 8 communities, modularity 0.415 |
| Label Propagation | collapses into one giant community (hubs spread their label) |
| vs departments | NMI 0.60, ARI 0.33; departments stay whole but are grouped into clusters |
| Personalized PageRank | 65% of a person's 10 most similar people share their community (15% by chance) |

**Answer:** mostly yes, but the real working units are clusters of departments, tied together by a few D36 hubs and four brokers.

## Repository

```
email_eu_core_neo4j.cypher      all Neo4j / GDS queries, in order, with expected values
email_eu_core_analysis.ipynb    plots, random-graph comparison, NMI/ARI, personalized PageRank
communities_from_neo4j.csv      Louvain and LPA labels exported from Neo4j
figures/                        charts used in the report and slides
screenshots/                    Neo4j query results and the arrows.app schema
report/                         report (PDF), slides (PDF and PPTX)
data/                           put the SNAP files here (see below)
```

## How to reproduce

1. **Neo4j:** create a Neo4j 5+ database, install the Graph Data Science plugin, restart it, then run `email_eu_core_neo4j.cypher` block by block. The data is loaded straight from the SNAP URLs, no download needed.
2. **Python:** download and unzip `email-Eu-core.txt.gz` and `email-Eu-core-department-labels.txt.gz` from the [SNAP page](https://snap.stanford.edu/data/email-Eu-core.html) into `data/`, then run the notebook:

```bash
pip install pandas numpy networkx scikit-learn matplotlib jupyter
jupyter notebook email_eu_core_analysis.ipynb
```

The notebook uses `communities_from_neo4j.csv` when it is present, so its figures match the Neo4j results.

## Graph model

`(:Person {id, department})-[:EMAILED]->(:Person)` — directed, unweighted (an edge means at least one e-mail).

![schema](screenshots/schema_arrows.png)

## References

- SNAP: [email-Eu-core network](https://snap.stanford.edu/data/email-Eu-core.html)
- J. Leskovec, J. Kleinberg, C. Faloutsos. *Graph Evolution: Densification and Shrinking Diameters.* ACM TKDD, 2007.
- H. Yin, A. Benson, J. Leskovec, D. Gleich. *Local Higher-order Graph Clustering.* KDD 2017.
- Neo4j Graph Data Science documentation.

## Contributors

- Fahd Chaib
- Abdallah Alnajjar
- Mohamed Taha El Azizi
