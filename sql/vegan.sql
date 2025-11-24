drop view if exists vegan_groups;

create view vegan_groups as
  select '0200' as FdGrp_Cd
  union all select '1100'
  union all select '1200'
  union all select '1600'
  union all select '2000';

 
