import { contentSearchText } from '../dto/dishContentTranslations';
import { AppError } from '../../../core/errors/AppError';
import { postgresDishes, PostgresDishRepository } from '../../../infrastructure/postgres/repositories/PostgresCatalogRepositories';
import { toDishDto } from '../dto/dishDto';
import { EntitlementService, PostgresEntitlementRepository } from '../../entitlements/services/entitlementService';
import { queryPostgres, withPostgresAdvisoryLock, withPostgresTransaction } from '../../../shared/db/postgresClient';

import { DishListOptions, PaginatedDishResult, paginateDishes } from './dishListFilters';

interface CreateCustomDishInput {name:string;cuisine:string;mood:string|string[];dishRegister:string;type?:string;description?:string;diet?:string[];source?:string[];season?:string[];ingredients:Array<{name:string;quantity?:string;unit?:string}>;cookTime:number;servings:string;steps:Array<{step:number;text:string}>;imageUrl?:string;imagePublicId?:string}
interface CustomDishDependencies {
  withLock: typeof withPostgresAdvisoryLock;
  entitlements: (query: typeof queryPostgres) => Pick<EntitlementService, 'getEffectiveEntitlements'>;
  dishes: (query: typeof queryPostgres) => Pick<PostgresDishRepository, 'countMyCustomDishes' | 'createCustomDish'>;
}
export class DishService {
 private readonly custom: CustomDishDependencies;
 constructor(custom: Partial<CustomDishDependencies> = {}) {
   this.custom = {
     withLock: withPostgresAdvisoryLock,
     entitlements: (query) => new EntitlementService(new PostgresEntitlementRepository(query)),
     dishes: (query) => new PostgresDishRepository(query),
     ...custom,
   };
 }
 async listDishes(userId: string, query?: string, returnAll = false) {
   const rows = await postgresDishes.listLightweight(userId);
   const search = query?.trim().toLowerCase();
   const matches = search ? rows.filter(row => contentSearchText(row).includes(search)) : rows;
   return matches.slice(0, returnAll ? undefined : 50).map(toDishDto).filter(Boolean);
 }
 async listDishesPage(userId: string, options: DishListOptions): Promise<PaginatedDishResult> {
   return paginateDishes(await postgresDishes.listLightweight(userId), options);
 }
 async searchDishes(userId:string,q:string){return this.listDishes(userId,q);}
 async getDishById(userId:string,id:string){const d=await postgresDishes.getByPublicId(id.trim());if(!d||!this.visible(d,userId))throw new AppError('Dish not found',404,'DISH_NOT_FOUND');return toDishDto(d);}
 async getRandomDish(userId:string){const all=await postgresDishes.list(userId);if(!all.length)throw new AppError('Dish not found',404,'DISH_NOT_FOUND');return toDishDto(all[Math.floor(Math.random()*all.length)]);}
 async createCustomDish(userId: string, input: CreateCustomDishInput) {
   return this.custom.withLock(`custom-dish-limit:${userId}`, async (query) => {
     // Resolution, count and all creation queries use the locked transaction's
     // client. Other requests for this user must wait for its commit/rollback.
     const entitlement = await this.custom.entitlements(query).getEffectiveEntitlements(userId);
     const dishes = this.custom.dishes(query);
     const count = await dishes.countMyCustomDishes(userId);
     if (entitlement.limits.customDishes !== null && count >= entitlement.limits.customDishes) {
       throw new AppError('Premium is required to create more custom dishes.', 403, 'PREMIUM_CUSTOM_DISH_LIMIT', {limit: entitlement.limits.customDishes});
     }
     return toDishDto(await dishes.createCustomDish(userId, this.clean(input)));
   });
 }
 async updateMyCustomDish(userId:string,id:string,input:CreateCustomDishInput){return withPostgresTransaction(async()=>{await queryPostgres('select id from dishes where id::text=$1 or legacy_mongo_id=$1 for update',[id]);return this.updateMyCustomDishLocked(userId,id,input);});}
 private async updateMyCustomDishLocked(userId:string,id:string,input:CreateCustomDishInput){const result=await postgresDishes.updateCustomDish(userId,id,this.clean(input));if(result==='forbidden')throw new AppError('You can only edit your own dishes.',403,'CUSTOM_DISH_FORBIDDEN');if(!result)throw new AppError('Custom dish not found',404,'CUSTOM_DISH_NOT_FOUND');return toDishDto(result);}
 async listMyCustomDishes(userId:string){return (await postgresDishes.listMyCustomDishes(userId)).map(toDishDto).filter(Boolean);}
 async deleteMyCustomDish(userId:string,id:string){const result=await postgresDishes.deleteCustomDish(userId,id);if(result==='forbidden')throw new AppError('You can only delete your own dishes.',403,'CUSTOM_DISH_FORBIDDEN');if(result==='missing')throw new AppError('Custom dish not found',404,'CUSTOM_DISH_NOT_FOUND');return{deleted:true};}
 private clean(i:CreateCustomDishInput){return{...i,name:i.name.trim(),cuisine:i.cuisine.trim(),mood:(Array.isArray(i.mood)?i.mood:[i.mood]).map(x=>x.trim()).filter(Boolean),dishRegister:i.dishRegister.trim().toLowerCase(),ingredients:i.ingredients.map(x=>({...x,name:x.name.trim()})).filter(x=>x.name),steps:i.steps.map((x,n)=>({step:x.step??n+1,text:x.text.trim()})).filter(x=>x.text),cookTime:Math.max(0,Math.trunc(i.cookTime||0)),servings:i.servings.trim()};}
 private visible(d:any,u:string){return d.status==='approved'&&(d.visibility==='public'||d.ownerId===u);}
}
